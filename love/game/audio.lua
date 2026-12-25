-- Playback owner for FFA's sound effects and music.
--
-- love/assets/apu_program.lua decodes the bank-$0F sound-effect programs, love/assets/
-- music_program.lua decodes the music programs, and love/game/dmg_synth.lua turns register
-- writes into PCM. This module owns what happens to a decoded request in the shipping product:
-- the request queues, the two voices, the per-frame lifecycle and chunked PCM delivery. The
-- lifecycle rules are the source's:
--
--   * soundEffectPlay (0f:493c) loads both channel pointers and sets both duration counters
--     to 1, so a request takes effect on the next soundEffectPlayStep frame, not on the frame
--     it was issued.
--   * runSoundEngineReal (0f:4037) reads hSFX and calls soundEffectPlay whenever a request is
--     pending, and soundEffectPlay clears hSFX (0f:4961). A request issued while another is
--     still sounding therefore REPLACES it rather than queueing behind it.
--   * A one-shot request ends when its decoded duration counters reach zero: the frame that
--     reads the terminator writes the last registers and then goes silent.
--   * A looping request (its program revisits an earlier per-channel state, which is how the
--     source's own loop instruction behaves) repeats for as long as it is the active voice and
--     ends only when a later source request replaces it.
--   * musicSongInit (0f:409e) re-initialises whenever hCurrentMusic differs from hPlayingMusic,
--     so a music request replaces the song before it, and a song number of zero is silence
--     rather than a song. musicSpecialSongCheckFinished (0f:411d) ends a song once all three of
--     its channels are ended; until then it keeps sounding, and the sequencer's state repeating
--     is the differential's observation rather than the source's rule, so it does not end one.
--
-- Music and effects write to ONE chip (love/game/dmg_synth.lua), as they do on the console, and the chip is rendered once per
-- frame after both have written. That is what makes an effect take channel 1 from the song: soundEffectPlay (0f:493c) sets
-- wSoundEffectDurationChannel1, the music engine leaves channel 1 alone while it is not zero, and the effect's terminator
-- (0f:4982) gives the channel back through soundEffectRestoreChannel1 (love/game/channel1_restore.lua) and silences channel 4
-- (soundEffectMuteChannel4, 0f:4170).
--
-- pull() hands the rendered samples out in the caller's sizes and never changes them.

local ApuProgram = require("love.assets.apu_program")
local Channel1Restore = require("love.game.channel1_restore")
local DmgSynth = require("love.game.dmg_synth")
local MusicProgram = require("love.assets.music_program")
local MusicState = require("love.game.music_state")
local MusicVoice = require("love.game.music_voice")

local Audio = {}
Audio.__index = Audio

Audio.DEFAULT_CHUNK_SAMPLES = 1024

local function failure(message)
    return nil, message
end

local function whole(value)
    return type(value) == "number" and value == math.floor(value)
end

function Audio.new(options)
    options = options or {}
    if type(options.rom) ~= "string" or #options.rom == 0 then
        return failure("audio playback needs the FFA ROM bytes to decode requests")
    end
    local chunk_samples = options.chunk_samples or Audio.DEFAULT_CHUNK_SAMPLES
    if not whole(chunk_samples) or chunk_samples < 1 then
        return failure("audio chunk size must be a positive whole number of samples")
    end
    return setmetatable({
        rom = options.rom,
        synth = options.synth or DmgSynth.new(),
        chunk_samples = chunk_samples,
        queued_request_id = nil,
        voice = nil,
        queued_music_request_id = nil,
        music = nil,
        buffer = {},
        buffer_head = 1,
        buffer_tail = 0,
        rendered_frames = 0,
        started_requests = 0,
        completed_requests = 0,
        replaced_requests = 0,
        started_music_requests = 0,
        replaced_music_requests = 0,
        channel_1_restores = 0,
        tracks = {}, -- the effect's channel-1 and channel-4 programs that are still running
        effect_holds_channel_1 = false, -- wSoundEffectDurationChannel1 is not zero
    }, Audio)
end

-- A request is queued, never played immediately. One arriving while another voice is still
-- sounding replaces that voice, matching soundEffectPlay's unconditional reset.
function Audio:request(request_id)
    if not whole(request_id) or request_id < ApuProgram.REQUEST_FIRST_ID
        or request_id > ApuProgram.REQUEST_COUNT then
        return failure(string.format("sound request $%s is outside the source's $%02x..$%02x range",
            tostring(request_id), ApuProgram.REQUEST_FIRST_ID, ApuProgram.REQUEST_COUNT))
    end
    if self.voice ~= nil then
        self.replaced_requests = self.replaced_requests + 1
    end
    self.queued_request_id = request_id
    return { ok = true, queued = request_id }
end

-- The boundary love/game/script_events.lua's injected music_request calls: a `set_music` semantic
-- ID from the game. Zero is musicSongInit's silence case rather than a song, so it stops the music
-- voice instead of starting one, and anything above $1e is not one of the thirty songs
-- musicSongChannelPointers holds.
function Audio:music_request(request_id)
    if not whole(request_id) or request_id < 0 or request_id > MusicProgram.REQUEST_COUNT then
        return failure(string.format("music request $%s is outside the source's $00..$%02x range",
            tostring(request_id), MusicProgram.REQUEST_COUNT))
    end
    self.queued_music_request_id = request_id
    return { ok = true, queued = request_id }
end

function Audio:is_playing_music()
    return self.music ~= nil
end

function Audio:playing_music_request_id()
    return self.music ~= nil and self.music.request_id or nil
end

function Audio:pending_music_request_id()
    return self.queued_music_request_id
end

function Audio:is_playing()
    return self.voice ~= nil
end

function Audio:playing_request_id()
    return self.voice ~= nil and self.voice.request_id or nil
end

function Audio:pending_request_id()
    return self.queued_request_id
end

function Audio:loop_period_ticks()
    if self.voice == nil or not self.voice.looping then return 0 end
    return self.voice.loop_period_ticks
end

-- How many times the playing voice has completed a loop period. A looping request's source
-- program jumps back on its own loop instruction, so this counts those jumps.
function Audio:loop_count()
    if self.voice == nil then return 0 end
    return self.voice.loops
end

-- One channel's program from its first frame. One that loops goes back to its own loop's first event, so an effect's two channels
-- can repeat with different periods.
local function new_track(channel, trace)
    return { channel = channel, events = trace.events, total_ticks = trace.total_ticks, tick = 0, cursor = 1,
        loops = trace.loop_event_index >= 0, loop_cursor = trace.loop_event_index + 1, loop_tick = trace.loop_start_tick }
end

function Audio:_new_voice(request_id)
    local trace, trace_error = ApuProgram.decode_and_run(self.rom, request_id)
    if trace == nil then
        return failure(string.format("sound request $%02x: %s", request_id, trace_error))
    end
    self.started_requests = self.started_requests + 1
    -- soundEffectPlay (0f:493c) replaces both programs, so one that had not reached its terminator never restores.
    self.tracks = { new_track("square", trace.channel_1), new_track("noise", trace.channel_4) }
    self.effect_holds_channel_1 = true
    return { request_id = request_id, looping = trace.looping, loop_period_ticks = trace.loop_period_ticks,
        one_shot_ticks = trace.total_ticks, phase_tick = 0, loops = 0 }
end

-- soundEffectPlayStep (0f:4965) for one channel. Answers whether it gave channel 1 back to the music.
function Audio:_step_track(track)
    if track.tick == track.total_ticks then
        if not track.loops then
            track.ended = true
            if track.channel == "square" then return self:_restore_channel_1() end
            return self.synth:write_noise({ 0x00, 0x00 }, 0x80)
        end
        track.tick, track.cursor = track.loop_tick, track.loop_cursor
    end
    local event = track.events[track.cursor]
    if event and event.start_tick == track.tick then
        local written, write_error
        if track.channel == "square" then written, write_error = self.synth:write_square(event.registers)
        else written, write_error = self.synth:write_noise(event.registers, event.trigger) end
        if not written then return failure(write_error) end
        track.cursor = track.cursor + 1
    end
    track.tick = track.tick + 1
    return { ok = true }
end

-- soundEffectRestoreChannel1 (0f:414d). Its bytes are the music engine's. With no song they are what musicInitChannels put there,
-- whose pan is $00, both sides off (0f:418a), so channel 1 is left as it is and _pan() silences it.
function Audio:_restore_channel_1()
    self.effect_holds_channel_1 = false
    if self.music == nil then return { ok = true, restored = false } end
    local restore, restore_error = Channel1Restore.apply(self.music:channel_1_restore_snapshot())
    if restore == nil then return failure(restore_error) end
    local written, write_error = self.synth:write_square(restore.registers)
    if written == nil then return failure(write_error) end
    self.music:restore_pan(restore.stereo_pan)
    self.channel_1_restores = self.channel_1_restores + 1
    return { ok = true, restored = true }
end

-- NR51: the song's own pan for its three channels, and both sides for whatever an effect holds (0f:49b0, 0f:4a05).
function Audio:_pan()
    local pan = self.music and self.music:register(MusicState.NR51_PAN) or 0x00
    local held = pan - pan % 2 - math.floor(pan / 0x10) % 2 * 0x10 + 0x11
    if self.effect_holds_channel_1 then pan = held end
    return pan - math.floor(pan / 8) % 2 * 8 - math.floor(pan / 0x80) * 0x80 + 0x88
end

-- muteSoundEngine (0f:40d1): the three music channels at a frequency far above hearing, and channel 4 off.
function Audio:_mute()
    self.synth.square:write_register(1, 0x00)
    for _, name in ipairs({ "square", "square2", "wave" }) do
        self.synth[name]:write_register(4, 0xFF)
        self.synth[name]:write_register(5, 0x07)
    end
    self.synth:write_noise({ 0x00 }, 0x80)
end

function Audio:_render()
    self.synth:write_pan(self:_pan())
    self.synth:advance_frame()
    self.rendered_frames = self.rendered_frames + 1
    for _, sample in ipairs(self.synth:take_samples()) do
        self.buffer_tail = self.buffer_tail + 1
        self.buffer[self.buffer_tail] = sample
    end
end

-- musicSongInit / musicSongPlay then musicPlayStep: runSoundEngineReal (0f:403d) steps the music
-- before the sound effects (0f:4040), so the music voice sees this frame's sound-effect duration
-- before soundEffectPlayStep decrements it.
function Audio:_advance_music()
    if self.queued_music_request_id ~= nil then
        local request_id = self.queued_music_request_id
        self.queued_music_request_id = nil
        if MusicState.is_silence_request(request_id) then
            -- 0f:40a0: a song number of zero re-initialises the engine and returns, so there is
            -- no voice left to play.
            self.music = nil
            self:_mute()
            return { ok = true, started = 0 }
        end
        local voice, voice_error = MusicVoice.new(self.rom, request_id, self.synth)
        if voice == nil then
            self.music = nil
            return failure(voice_error)
        end
        if self.music ~= nil then
            self.replaced_music_requests = self.replaced_music_requests + 1
        end
        self.music = voice
        self.started_music_requests = self.started_music_requests + 1
        return { ok = true, started = request_id }
    end
    if self.music == nil then return { ok = true } end
    local stepped, step_error = self.music:advance(self.effect_holds_channel_1 and 1 or 0)
    if stepped == nil then
        self.music = nil
        return failure(step_error)
    end
    return { ok = true }
end

-- Advance one game frame: honour a queued request, apply that frame's decoded register writes,
-- render one frame of PCM, then retire a finished one-shot voice. Returns the request id that
-- started this frame, if any.
function Audio:advance()
    local started = nil
    if self.queued_request_id ~= nil then
        local request_id = self.queued_request_id
        self.queued_request_id = nil
        local voice, start_error = self:_new_voice(request_id)
        if voice == nil then
            self.voice = nil
            return failure(start_error)
        end
        self.voice = voice
        started = request_id
    end
    local music, music_error = self:_advance_music()
    if music == nil then return failure(music_error) end
    local restored = nil
    for index = #self.tracks, 1, -1 do
        local stepped, step_error = self:_step_track(self.tracks[index])
        if stepped == nil then return failure(step_error) end
        if stepped.restored ~= nil then restored = stepped.restored end
        if self.tracks[index].ended then table.remove(self.tracks, index) end
    end
    if self.music or #self.tracks > 0 or not self.synth:is_quiet() then self:_render() end
    local voice = self.voice
    if voice ~= nil then
        voice.phase_tick = voice.phase_tick + 1
        if voice.looping then
            if voice.phase_tick >= voice.loop_period_ticks then
                voice.phase_tick = 0
                voice.loops = voice.loops + 1
            end
        elseif voice.phase_tick >= voice.one_shot_ticks then
            self.voice = nil
            self.completed_requests = self.completed_requests + 1
        end
    end
    return {
        ok = true,
        started = started,
        restored_channel_1 = restored,
        playing = self:is_playing(),
        music_started = music.started,
        music_playing = self:is_playing_music(),
    }
end

-- Hand out at most `count` samples (default: the configured chunk size). This partitions the
-- rendered buffer; it never resamples, filters, reorders or re-renders anything.
function Audio:pull(count)
    count = count or self.chunk_samples
    if not whole(count) or count < 0 then
        return failure("audio pull size must be a whole number of samples")
    end
    local chunk = {}
    while #chunk < count and self.buffer_head <= self.buffer_tail do
        chunk[#chunk + 1] = self.buffer[self.buffer_head]
        self.buffer[self.buffer_head] = nil
        self.buffer_head = self.buffer_head + 1
    end
    if self.buffer_head > self.buffer_tail then
        self.buffer_head, self.buffer_tail = 1, 0
    end
    return { ok = true, samples = chunk, remaining = self:pending_samples() }
end

function Audio:pending_samples()
    return self.buffer_tail - self.buffer_head + 1
end

function Audio:stats()
    return {
        rendered_frames = self.rendered_frames,
        started_requests = self.started_requests,
        completed_requests = self.completed_requests,
        replaced_requests = self.replaced_requests,
        started_music_requests = self.started_music_requests,
        replaced_music_requests = self.replaced_music_requests,
        channel_1_restores = self.channel_1_restores,
        pending_samples = self:pending_samples(),
    }
end

return Audio
