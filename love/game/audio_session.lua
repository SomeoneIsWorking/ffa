-- Routing owner: turns the source's sound and music requests into playback.
--
-- The game records every sound and music request as a semantic ID -- a status-infliction
-- soundEffectPlay, a room-story or chest-script sound effect, a set_music -- and until now nothing
-- consumed them. This module is the one place that does. It owns the decoded sound-effect voice
-- (love/game/audio.lua), the host device (love/game/audio_sink.lua) and the dispatch log, and it
-- answers two request boundary methods the source owners already know how to call:
--
--   session:sound_effect(id)   -- love/game/script_events.lua's injected sound-effect boundary
--   session:music_request(id)  -- love/game/script_events.lua's injected music boundary
--
-- Both return { ok = true, ... } for a request the session accepted and recorded, because a
-- source script rule must not fail because a voice or a device is missing. What actually happened
-- is never dressed up as success: the result says whether a voice accepted the request, and
-- session:state() carries the device, the delivered sample count and the reason for anything the
-- device could not take. No result field claims a sound was heard.
--
-- The music voice is optional and duck-typed, because a session can be built without one. A music
-- owner is usable when it answers request(id) -> { ok = true } | nil, reason; the session prefers an
-- owner passed in as options.music, then a music_request method on the sound owner itself, so
-- either shape routes without changing this file. love/game/audio.lua now carries music_request, so
-- a session with ROM bytes has a music voice and reports voice = "music_owner"; only a session
-- built without ROM bytes reports "no_music_voice". Either way a set_music request is recorded and
-- the room story carrying it carries on.
--
-- This module never touches love.audio and never reads another owner's fields. The runtimes that
-- produce a request hand it to session:sound_effect at the moment they produce it, so no request
-- can be dispatched twice by a field that still holds last tick's value.

local Audio = require("love.game.audio")
local AudioSink = require("love.game.audio_sink")
local EngineChip = require("love.game.engine_chip")
local SoundApart = require("love.game.sound_apart")
local WoodSounds = require("love.game.wood_sounds")

local Session = {}
Session.__index = Session

Session.DECODED_SOURCE = "decoded_source"
Session.NO_SOUND_SOURCE = "no_sound_source"
Session.MUSIC_OWNER = "music_owner"
Session.NO_MUSIC_VOICE = "no_music_voice"
Session.SOUND_EFFECT = "sound_effect"
Session.MUSIC = "music"
-- The dispatch log is a bounded window of recent requests. The counters beside it are not
-- bounded: they are the session's lifetime totals.
Session.REQUEST_HISTORY = 64

local function failure(message)
    return nil, message
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- A duck-typed call into an owner this module does not own. A missing or throwing method is a
-- degradation to report, never an error that stops the game.
local function ask(owner, method, default)
    if owner == nil or type(owner[method]) ~= "function" then return default end
    local ok, value = pcall(owner[method], owner)
    if not ok then return default end
    return value
end

local function accepts(owner, method)
    return owner ~= nil and type(owner[method]) == "function"
end

-- Where a set_music request goes: a music owner handed in by the session's caller, or a music
-- request method the sound owner itself grew. Resolved once, so a request is dispatched to
-- exactly one place.
local function resolve_music_target(music, sound)
    if accepts(music, "request") then
        return { owner = music, method = "request" }
    end
    if accepts(sound, "music_request") then
        return { owner = sound, method = "music_request" }
    end
    return nil
end

-- The session is always constructible. Without ROM bytes there is nothing to decode a request
-- against, and the session says so rather than refusing to exist: the source owners call the
-- boundary unconditionally, so the boundary has to answer. With `apart` and a device the sound is made by a thread of its own.
function Session.new(options)
    options = options or {}
    local self = setmetatable({
        sink = options.sink or AudioSink.new(),
        sound = nil,
        sound_reason = "",
        filesystem = options.filesystem,
        music_target = nil,
        requests = {},
        sound_effect_requests = 0,
        music_requests = 0,
        refused_requests = 0,
        rendered_frames = 0,
        delivered_samples = 0,
        undelivered_samples = 0,
    }, Session)
    if type(options.rom) ~= "string" or #options.rom == 0 then
        self.sound_reason = "no FFA ROM bytes, so no source request can be decoded"
    elseif options.apart and self.sink:is_open() then
        self.sound = SoundApart.new(options.rom, self.sink.device.source)
    else
        local sound, sound_error = Audio.new({ rom = options.rom,
            synth = EngineChip.available() and self.sink.device.queue and EngineChip.new() or nil })
        if sound == nil then
            self.sound_reason = sound_error
        else
            self.sound = sound
        end
    end
    self.music_target = resolve_music_target(options.music, self.sound)
    return self
end

function Session:_record(kind, id)
    local entry = { sequence = #self.requests + 1, kind = kind, id = id }
    self.requests[#self.requests + 1] = entry
    while #self.requests > Session.REQUEST_HISTORY do
        table.remove(self.requests, 1)
    end
    return entry
end

-- Dispatch one source sound-effect request. The decoded voice takes it on the next sound tick,
-- exactly as the source's runSoundEngineReal does through hSFX, so this returns whether the
-- request was queued and never claims it was heard.
function Session:sound_effect(request_id)
    if not is_byte(request_id) then
        return failure("sound effect request must be an unsigned byte")
    end
    self:_record(Session.SOUND_EFFECT, request_id)
    self.sound_effect_requests = self.sound_effect_requests + 1
    if self.sound == nil then
        self.refused_requests = self.refused_requests + 1
        return { ok = true, sound_effect_request = request_id, accepted = false, queued = false,
            reason = self.sound_reason }
    end
    local queued = self.sound:request(request_id)
    if queued == nil then
        -- The decoded range is bounded, and a source request outside it has no program to play.
        -- It is counted and reported, not dropped and not allowed to fail the rule that made it.
        self.refused_requests = self.refused_requests + 1
        return { ok = true, sound_effect_request = request_id, accepted = false, queued = false,
            reason = "request $" .. string.format("%02x", request_id) .. " is outside the decoded range" }
    end
    return { ok = true, sound_effect_request = request_id, accepted = true, queued = true, reason = "" }
end

-- Dispatch one set_music request. The music programs are not ported, so with no music voice this
-- records the request and reports voice = "no_music_voice"; the source rule that issued it still
-- succeeds, which is what the product does today.
-- One of our own sounds, which no channel of the game's machine plays (love/game/wood_sounds.lua).
function Session:sample(name)
    self.own = self.own or {}
    if name == "shear" then -- another take each time
        self.take = (self.take or 0) % #WoodSounds.LEAVES + 1
        name = WoodSounds.LEAVES[self.take]
    end
    if accepts(self.sound, "sample") then
        self:_record("sample", name)
        if not self.sink.muted then self.sound:sample(name, self.sink.volume) end
        return true
    end
    self.own[name] = self.own[name] or (WoodSounds[name] and WoodSounds[name]() or WoodSounds.recorded(self.filesystem, name))
    self:_record("sample", name)
    return self.sink:one_shot(self.own[name], WoodSounds.RATE)
end

function Session:music_request(music_id)
    if not is_byte(music_id) then
        return failure("music request must be an unsigned byte")
    end
    self.song, self.jingle = music_id, nil
    return self:_play(music_id)
end

-- setTemporaryMusic 00:11A8 and startLevelUp 00:3E79 write hCurrentMusic alone: wMusic stays the place's own song.
function Session:play_jingle(music_id)
    if not is_byte(music_id) then
        return failure("music request must be an unsigned byte")
    end
    self.jingle = music_id
    return self:_play(music_id)
end

-- clearTemporaryMusic 00:11B1 and openLevelUpStatusScreen 02:4EF7: back to the song the jingle broke into.
function Session:resume_song()
    if not self.jingle then return { ok = true, changed = false } end
    self.jingle = nil
    return self:_play(self.song or 0)
end

function Session:_play(music_id)
    self:_record(Session.MUSIC, music_id)
    self.music_requests = self.music_requests + 1
    if self.music_target == nil then
        return { ok = true, music_request = music_id, voice = Session.NO_MUSIC_VOICE,
            accepted = false, reason = "no music voice owns set_music request "
                .. string.format("$%02x", music_id) }
    end
    local owner, method = self.music_target.owner, self.music_target.method
    local ok, result = pcall(owner[method], owner, music_id)
    if not ok or type(result) ~= "table" or result.ok ~= true then
        return { ok = true, music_request = music_id, voice = Session.MUSIC_OWNER, accepted = false,
            reason = "the music voice refused set_music request " .. string.format("$%02x", music_id) }
    end
    return { ok = true, music_request = music_id, voice = Session.MUSIC_OWNER, accepted = true, reason = "" }
end

-- The dispatch log, newest last. The selftest reads it to prove each recorded request reached the
-- owner once and only once.
function Session:dispatch_log()
    local log = {}
    for index, entry in ipairs(self.requests) do
        log[index] = { sequence = entry.sequence, kind = entry.kind, id = entry.id }
    end
    return log
end

-- One sound tick: advance the decoded voice one game frame, hand everything it rendered to the
-- device, and observe the device. Returns the request id that started this tick, if any.
function Session:tick()
    local started = nil
    if self.sound ~= nil then
        local advanced = self.sound:advance()
        if advanced == nil then
            return failure("the decoded sound voice could not advance a frame")
        end
        started = advanced.started
        self.rendered_frames = self.rendered_frames + 1
        local drained, drain_error = self:_drain()
        if drained == nil then return failure(drain_error) end
    end
    return { ok = true, started = started, sink = self.sink:tick() }
end

-- The screens outside the game's own steps (the title, the options) keep the song going by the clock.
Session.STEP_SECONDS = 1 / 59.727500569606
function Session:play_on(delta_seconds)
    self.owed = math.min((self.owed or 0) + math.max(0, delta_seconds), 8 * Session.STEP_SECONDS)
    while self.owed >= Session.STEP_SECONDS do
        self.owed = self.owed - Session.STEP_SECONDS
        assert(self:tick())
    end
end

-- The rendered buffer is drained in full every tick, whatever the device did with it, so the
-- voice never accumulates a backlog the device could not take.
function Session:_drain()
    local synth = self.sound.synth
    if synth and synth.take_frames then
        for _, data in ipairs(synth:take_frames()) do self.sink.device:queue(data) end
        return 0, 0
    end
    local chunk_size = self.sound.chunk_samples or Audio.DEFAULT_CHUNK_SAMPLES
    local delivered, undelivered = 0, 0
    while true do
        local chunk = self.sound:pull(chunk_size)
        if chunk == nil then
            return failure("the decoded sound voice could not hand out its rendered samples")
        end
        local count = #chunk.samples
        if count == 0 then break end
        local fed = self.sink:feed(chunk.samples)
        if fed == nil then
            return failure("the audio sink refused the rendered samples")
        end
        delivered, undelivered = delivered + fed.delivered, undelivered + fed.undelivered
        if count < chunk_size then break end
    end
    self.delivered_samples = self.delivered_samples + delivered
    self.undelivered_samples = self.undelivered_samples + undelivered
    return delivered, undelivered
end

function Session:set_volume(volume)
    return self.sink:set_volume(volume)
end

function Session:set_muted(muted)
    return self.sink:set_muted(muted)
end

function Session:state()
    local sink = self.sink:state()
    return {
        sound_source = self.sound ~= nil and Session.DECODED_SOURCE or Session.NO_SOUND_SOURCE,
        sound_source_reason = self.sound_reason,
        music_voice = self.music_target ~= nil and Session.MUSIC_OWNER or Session.NO_MUSIC_VOICE,
        device = sink.device,
        device_reason = sink.reason,
        playing_request_id = ask(self.sound, "playing_request_id", -1),
        pending_request_id = ask(self.sound, "pending_request_id", -1),
        rendered_frames = self.rendered_frames,
        delivered_samples = self.delivered_samples,
        undelivered_samples = self.undelivered_samples,
        shed_buffers = sink.shed_buffers,
        sound_effect_requests = self.sound_effect_requests,
        music_requests = self.music_requests,
        refused_requests = self.refused_requests,
        volume = sink.volume,
        muted = sink.muted,
        last_reason = sink.last_reason,
    }
end

function Session:release()
    -- The decoded voice owns no host resource of its own, so release is optional on it.
    ask(self.sound, "release", nil)
    self.sound, self.music_target = nil, nil
    self.sound_reason = "the audio session was released"
    return self.sink:release()
end

return Session
