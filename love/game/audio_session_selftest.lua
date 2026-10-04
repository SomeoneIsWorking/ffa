-- Selftest for the audio routing owner and its host sink.
--
-- love/game/audio_selftest.lua proves that a decoded source request becomes PCM. This proves what
-- the shipping product depends on and that one cannot see: that the semantic IDs the game records
-- -- the status-infliction soundEffectPlay, a room-story or chest-script sound effect, a set_music
-- -- actually reach the playback owner, that each reaches it exactly once, and that the sink is
-- safe to construct and tick with no audio device at all, which is the state the windowless
-- engine smoke runs in.
--
-- The host device is injected as the boundary love/game/audio_sink.lua documents, so the samples
-- asserted here are the real rendered integers on their way to the device rather than a count of
-- calls. The one place the host engine's own API shape is asserted is a stand-in for love.audio
-- and love.sound: the conversion and the call order this module owns -- sample count first,
-- one-based channel, normalized value, :queue rather than an enqueue -- are exactly what a silent
-- or crashing device would come from, so they are checked rather than assumed.

local AudioSession = require("love.game.audio_session")
local AudioSink = require("love.game.audio_sink")
local DmgSynth = require("love.game.dmg_synth")
local AttackAssets = require("love.assets.attack")
local AttackRuntime = require("love.game.attack_runtime")
local ScriptEvents = require("love.game.script_events")
local StatusInfliction = require("love.game.status_infliction")
local RoomStoryRunner = require("love.game.room_story_runner")
local ChestRunner = require("love.game.npc_chest_script_runner")
local RoomStoryProgram = require("love.assets.room_story_program")

local Selftest = {}

Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
-- Request $06 is what StatusInfliction:begin returns for an inflicted status, $0d is the damage
-- reaction's own soundEffectPlay, and $07 is the set_music id the fixture story program carries.
Selftest.STATUS_SFX = 0x06
Selftest.DAMAGE_SFX = 0x0D
Selftest.STORY_SFX = 0x02
Selftest.STORY_MUSIC = 0x07

local function load_rom(path)
    local file = assert(io.open(path, "rb"), "audio session selftest cannot open " .. path)
    local bytes = file:read("*a")
    file:close()
    assert(type(bytes) == "string" and #bytes > 0, "audio session selftest read no ROM bytes")
    return bytes
end

-- A device boundary that keeps what it was given, so the samples asserted below are the rendered
-- integers themselves and not a count of how many times feed was called.
local function recording_device(limit)
    local device = { batches = {}, samples = {}, delivered = 0, volume = 1, stopped = false,
        released = false, why = "", queued = 0 }
    function device:reason() return self.why end
    function device:enqueue(samples)
        local copy = {}
        for index = 1, #samples do copy[index] = samples[index] end
        self.batches[#self.batches + 1] = copy
        self.queued = self.queued + 1
        return { ok = true, queued = 1 }
    end
    function device:free_buffer_count() return math.max(0, (limit or 8) - self.queued) end
    function device:is_playing() return self.queued > 0 and not self.stopped end
    function device:set_volume(volume) self.volume = volume; return { ok = true } end
    function device:stop() self.stopped = true end
    function device:release() self.released, self.why = true, "released" end
    return setmetatable(device, { __index = device })
end

-- A sword frame over a synthetic ROM, so a real attack slot can connect with a real target and the
-- damage reaction's own play_sfx reaches playback through the boundary love/app.lua injects.
local function sword_frame_fixture()
    local bytes = string.rep(string.char(0), 0x7100)
    local function put(offset, value)
        bytes = bytes:sub(1, offset) .. string.char(value) .. bytes:sub(offset + 2)
    end
    local base = AttackAssets.SWORD_FRAME_OFFSET
    put(base, 4)
    put(base + 1, 0x48)
    put(base + 2, 2)
    put(base + 3, 5)
    put(base + 4, 10)
    local stream_table = base + AttackAssets.FRAME_FIXED_BYTES
    for stream_index = 0, AttackAssets.DIRECTIONAL_STREAM_COUNT - 1 do
        put(stream_table + stream_index * 2, 0)
        put(stream_table + stream_index * 2 + 1, 0x70)
    end
    for _, entry in ipairs({ { 0x6FFF, 0x91 }, { 0x7000, 0x11 }, { 0x7001, 3 },
        { 0x7002, 0x10 }, { 0x7003, 0x50 }, { 0x7004, 0x91 }, { 0x7005, 0xF6 },
        { 0x7006, 0x0A }, { 0x7007, 0x90 } }) do
        put(entry[1], entry[2])
    end
    return assert(AttackAssets.decode_sword_frame(bytes))
end

-- The player stands one unit west of the target, which is inside the sword frame's ten-pixel
-- reach once the attack record's own offset is applied.
local function hit_target()
    return { object_id = 7, active = true, current_hp = 50, pending_damage = 0, collision_flags = 0x90,
        default_collision_flags = 0x90, behavior_delay = 1, movement_speed = 2,
        default_movement_speed = 2, damage_timer = 0, saved_speed = 0, pending_pose_selector = 0xFF,
        action_counter = 0, status_flags = 0, current_behavior = 0x10, action_phase = 2,
        direction = 0x02, stats = { physical_defense = 1, weakness_mask = 0, immunity_mask = 0 },
        position = { x = 3, y = 1, z = 4 } }
end

local function count_log(log, kind, id)
    local found = 0
    for _, entry in ipairs(log) do
        if entry.kind == kind and entry.id == id then found = found + 1 end
    end
    return found
end

local function peak_of(samples)
    local peak = 0
    for _, value in ipairs(samples) do peak = math.max(peak, value) end
    return peak
end

-- The one place the host engine's own API shape is exercised: a stand-in for love.audio and
-- love.sound that records how this module calls them. setSample's channel argument is one-based
-- and its value is normalized, so an implementation that wrote the raw integer or channel 0 would
-- fail here instead of producing noise on a real device.
local function engine_shaped_device()
    local calls = { sound_data = {}, queueable = {}, queued = {}, played = false, volume = nil }
    local function new_sound_data(sample_count, sample_rate, bit_depth, channels)
        local data = { sample_count = sample_count, sample_rate = sample_rate,
            bit_depth = bit_depth, channels = channels, written = {} }
        -- The host's setSample takes a one-based channel and a normalized value; recording both is
        -- how this selftest sees the conversion this module performs.
        function data:setSample(index, channel, value)
            self.written[#self.written + 1] = { index = index, channel = channel, value = value }
        end
        calls.sound_data[#calls.sound_data + 1] = data
        return data
    end
    local function new_queueable_source(sample_rate, bit_depth, channels, buffer_count)
        calls.queueable[#calls.queueable + 1] = {
            sample_rate = sample_rate, bit_depth = bit_depth,
            channels = channels, buffer_count = buffer_count }
        local source = { free = buffer_count }
        function source:queue(data)
            calls.queued[#calls.queued + 1] = data; self.free = self.free - 1
        end
        function source:getFreeBufferCount() return self.free end
        function source:isPlaying() return calls.played end
        function source:play() calls.played = true end
        function source:stop() calls.played = false end
        function source:setVolume(volume) calls.volume = volume end
        return source
    end
    return calls, new_sound_data, new_queueable_source
end

function Selftest.run()
    local rom = load_rom(Selftest.ROM_PATH)

    -- No host audio device at all: this is the windowless engine smoke's state, where love.audio
    -- is nil. The sink constructs, refuses every buffer with a reason, ticks, and says so. It must
    -- not claim a sound played and must not raise.
    local headless = assert(AudioSink.new())
    assert(not headless:is_open(), "a sink with no audio device reported an open device")
    assert(headless:reason() ~= "", "a sink with no audio device gave no reason")
    local refused = assert(headless:feed({ 1, 2, 3 }))
    assert(refused.ok == false and refused.delivered == 0 and refused.undelivered == 3
        and refused.reason ~= "", "a sink with no audio device did not report undelivered samples")
    local headless_state = headless:tick()
    assert(headless_state.device == AudioSink.NO_DEVICE and headless_state.reason ~= ""
        and headless_state.delivered_samples == 0 and headless_state.undelivered_samples == 3,
        "the headless sink state does not say that nothing was delivered")
    assert(assert(headless:tick()).device == AudioSink.NO_DEVICE,
        "the headless sink did not stay safe to tick")
    assert(assert(headless:stop()).ok and assert(headless:release()).ok)
    assert(not AudioSink.new({ volume = 2 }) and not AudioSink.new({ volume = "loud" })
        and not AudioSink.new({ device = 7 }))

    -- A session with no ROM decodes nothing, and says so, but still answers the boundary the
    -- source owners call: a recorded request must never fail the rule that issued it.
    local undecoded = AudioSession.new({})
    assert(undecoded:state().sound_source == AudioSession.NO_SOUND_SOURCE)
    local undecoded_sfx = assert(undecoded:sound_effect(Selftest.STATUS_SFX))
    assert(undecoded_sfx.ok and undecoded_sfx.accepted == false and undecoded_sfx.queued == false
        and undecoded_sfx.reason ~= "", "a session with no ROM claimed a sound request was taken")
    local undecoded_music = assert(undecoded:music_request(Selftest.STORY_MUSIC))
    assert(undecoded_music.ok and undecoded_music.voice == AudioSession.NO_MUSIC_VOICE
        and undecoded_music.accepted == false,
        "a session with no music voice claimed a music request was taken")
    assert(undecoded:state().sound_effect_requests == 1 and undecoded:state().music_requests == 1
        and undecoded:state().refused_requests == 1,
        "the undecoded session did not count what it refused")
    -- The tick is safe with nothing to decode and nothing to play into.
    assert(assert(undecoded:tick()).ok)
    assert(undecoded:state().delivered_samples == 0 and undecoded:state().device == AudioSink.NO_DEVICE)
    assert(not undecoded:sound_effect(-1) and not undecoded:sound_effect(256)
        and not undecoded:music_request(1.5) and not undecoded:sound_effect("six"))

    -- The status window's recorded soundEffectPlay reaches the decoded owner. The infliction
    -- window is what the product actually runs, so its own recorded id is the input here.
    local device = recording_device()
    local session = AudioSession.new({ rom = rom, sink = AudioSink.new({ device = device }) })
    assert(session:state().sound_source == AudioSession.DECODED_SOURCE
        -- love/game/audio.lua now carries a music_request method, so a decoded session resolves a
        -- music voice rather than reporting none. A session with nothing to decode still reports
        -- NO_MUSIC_VOICE above, which is the distinction this asserts.
        and session:state().music_voice == AudioSession.MUSIC_OWNER
        and session:state().device == AudioSink.OPEN, "the session did not open its device")
    local infliction = StatusInfliction.new()
    local opened = assert(infliction:begin(0x04, 0))
    assert(opened.started and opened.sfx_id == Selftest.STATUS_SFX,
        "the status infliction no longer records the source sound request")
    local dispatched = assert(session:sound_effect(opened.sfx_id))
    assert(dispatched.ok and dispatched.queued == true and dispatched.accepted == true,
        "the status sound request did not reach the decoded owner")
    assert(session.sound:pending_request_id() == Selftest.STATUS_SFX,
        "the decoded owner is not holding the status sound request")
    assert(count_log(session:dispatch_log(), AudioSession.SOUND_EFFECT, Selftest.STATUS_SFX) == 1,
        "the status sound request was not dispatched exactly once")

    -- It becomes audible: the request renders real PCM and the device takes those exact samples.
    local stepped = assert(session:tick())
    assert(stepped.started == Selftest.STATUS_SFX, "the decoded owner did not start the queued request")
    local audible = session:state()
    assert(audible.playing_request_id == Selftest.STATUS_SFX)
    assert(audible.delivered_samples > 0, "the rendered status sound never reached the device")
    assert(#device.batches > 0 and peak_of(device.batches[1]) > 0,
        "the device was handed a silent buffer")
    for _, value in ipairs(device.batches[1]) do
        assert(value >= 0 and value <= DmgSynth.MAX_SAMPLE,
            "a delivered sample is outside the mix's own integer range")
    end
    -- A later tick renders the rest of the request and nothing re-dispatches it.
    for _ = 1, 4 do assert(session:tick()) end
    assert(count_log(session:dispatch_log(), AudioSession.SOUND_EFFECT, Selftest.STATUS_SFX) == 1,
        "a sound request was dispatched again by a later tick")
    assert(session:state().delivered_samples > audible.delivered_samples,
        "ticking did not deliver more of the request")

    -- A request the decoder has no program for is counted and reported, never claimed as played,
    -- and never allowed to fail the source rule that issued it.
    local undecodable = assert(session:sound_effect(0))
    assert(undecodable.ok and undecodable.accepted == false and undecodable.reason ~= "",
        "an out-of-range sound request was reported as taken")
    assert(session:state().refused_requests == 1)

    -- A set_music id reaches the session's music boundary. With no music voice the request is
    -- recorded and the source rule that issued it still succeeds.
    -- A set_music id reaches the session's music boundary. `session` has a decoded sound owner that
    -- carries a music_request method, so it HAS a music voice; the no-voice case is the undecoded
    -- session, where the request is recorded and the source rule that issued it still succeeds.
    local progression = { get_script_flag = function() return { ok = true, set = false } end }
    local inventory = {}
    local voiceless_events = ScriptEvents.with_audio(progression, inventory, nil, undecoded)
    local voiceless_before = count_log(undecoded:dispatch_log(), AudioSession.MUSIC, Selftest.STORY_MUSIC)
    local voiceless = assert(voiceless_events:execute({ op = "set_music", request = Selftest.STORY_MUSIC }))
    assert(voiceless.ok and voiceless.music_request == Selftest.STORY_MUSIC
        and voiceless.voice == AudioSession.NO_MUSIC_VOICE and voiceless.accepted == false,
        "a set_music request with no music voice did not reach the session's music boundary")
    assert(count_log(undecoded:dispatch_log(), AudioSession.MUSIC, Selftest.STORY_MUSIC)
        == voiceless_before + 1,
        "the voiceless set_music request was not dispatched exactly once")
    local progression_owner = { get_script_flag = function() return { ok = true, set = false } end }
    local music_events = ScriptEvents.with_audio(progression_owner, inventory, nil, session)
    local music_result = assert(music_events:execute({ op = "set_music", request = Selftest.STORY_MUSIC }))
    assert(music_result.ok and music_result.music_request == Selftest.STORY_MUSIC
        and music_result.voice == AudioSession.MUSIC_OWNER and music_result.accepted == true,
        "a set_music request did not reach the decoded session's music boundary")
    assert(count_log(session:dispatch_log(), AudioSession.MUSIC, Selftest.STORY_MUSIC) == 1,
        "the set_music request was not dispatched exactly once")
    -- A music owner that answers is preferred, and gets the id exactly once.
    local music_calls = {}
    local voiced = AudioSession.new({ rom = rom, sink = AudioSink.new({ device = recording_device() }),
        music = { request = function(_, id)
            music_calls[#music_calls + 1] = id
            return { ok = true }
        end } })
    assert(voiced:state().music_voice == AudioSession.MUSIC_OWNER)
    local voiced_music = assert(voiced:music_request(Selftest.STORY_MUSIC))
    assert(voiced_music.voice == AudioSession.MUSIC_OWNER and voiced_music.accepted == true
        and #music_calls == 1 and music_calls[1] == Selftest.STORY_MUSIC,
        "a set_music request did not reach the music voice exactly once")
    local silent_music = AudioSession.new({ rom = rom,
        music = { request = function() return nil, "the music voice is not ready" end } })
    local refused_music = assert(silent_music:music_request(Selftest.STORY_MUSIC))
    assert(refused_music.ok and refused_music.accepted == false and refused_music.reason ~= "",
        "a refusing music voice was reported as having taken the request")

    -- A room story's sound_effect operand is dispatched as the instruction executes.
    local root = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    local programs = assert(RoomStoryProgram.decode_set(string.char(0xF9, Selftest.STORY_SFX, 0x00),
        { root })).programs
    local story = RoomStoryRunner.new(programs,
        ScriptEvents.with_audio(progression, inventory, nil, session))
    assert(story.error == "" and assert(story:start(root, { collision_flags = 0xC9, player_facing = 0 })).active)
    local story_event = assert(story:tick())
    assert(story_event.last_event.op == "sound_effect"
        and story_event.last_event.sound_effect == Selftest.STORY_SFX
        and story_event.last_event.effect.sound_effect_request == Selftest.STORY_SFX,
        "the room story did not execute its sound effect")
    assert(count_log(session:dispatch_log(), AudioSession.SOUND_EFFECT, Selftest.STORY_SFX) == 1,
        "the room story sound effect was not dispatched exactly once")
    assert(story:tick().state == RoomStoryRunner.COMPLETED)

    -- A chest script's sound_effect operand takes the same route.
    local chest_decoded = { programs = { [0x438] = { instructions = {
        { op = "sound_effect", operand = Selftest.DAMAGE_SFX }, { op = "end" } } } } }
    local chest = ChestRunner.new(chest_decoded,
        ScriptEvents.with_audio(progression, inventory, nil, session), { next_byte = function() return 0 end })
    assert(chest.error == "" and chest:start(0x438).ok)
    local chest_event = assert(chest:tick())
    assert(chest_event.last_event.sound_effect == Selftest.DAMAGE_SFX
        and chest_event.last_event.effect.sound_effect_request == Selftest.DAMAGE_SFX,
        "the chest script did not execute its sound effect")
    assert(chest:tick().state == ChestRunner.COMPLETED)
    assert(count_log(session:dispatch_log(), AudioSession.SOUND_EFFECT, Selftest.DAMAGE_SFX) == 1,
        "the chest sound effect was not dispatched exactly once")

    -- A room story event owner routes both of its audio instructions, and a caller with no audio
    -- session keeps the record-only behaviour the product has today.
    local RoomStoryEvents = require("love.game.room_story_events")
    local story_events = RoomStoryEvents.new(progression, inventory, nil, nil, nil, nil, nil, nil, nil,
        session)
    assert(story_events.music_requests == nil or #story_events.music_requests == 0)
    assert(assert(story_events:execute({ op = "set_music", request = Selftest.STORY_MUSIC })).ok)
    assert(#story_events.music_requests == 1 and story_events.music_requests[1] == Selftest.STORY_MUSIC)
    assert(assert(story_events:execute({ op = "sound_effect", request = Selftest.STORY_SFX })).ok)
    local offline_events = RoomStoryEvents.new(progression, inventory, nil, nil, nil, nil, nil, nil, nil)
    assert(assert(offline_events:execute({ op = "set_music", request = Selftest.STORY_MUSIC })).ok)
    assert(offline_events.music_requests[1] == Selftest.STORY_MUSIC,
        "an event owner with no audio session stopped recording its set_music id")

    -- The host engine's API shape, through a stand-in for love.audio and love.sound. This is the
    -- only assertion here that fakes the engine, and it exists because the traps it covers --
    -- sample count first, one-based channel, a normalized value, :queue -- are the ones that make
    -- a device silent or crash rather than report an error.
    local calls, new_sound_data, new_queueable_source = engine_shaped_device()
    local previous_love = rawget(_G, "love")
    _G.love = { audio = { newQueueableSource = new_queueable_source },
        sound = { newSoundData = new_sound_data } }
    local engine_sink = assert(AudioSink.new())
    local engine_state = engine_sink:state()
    assert(engine_state.device == AudioSink.OPEN and #calls.queueable == 1)
    local opened_source = calls.queueable[1]
    assert(opened_source.sample_rate == DmgSynth.SAMPLE_RATE and opened_source.bit_depth == 16
        and opened_source.channels == 1 and opened_source.buffer_count == 8,
        "the queueable source was not opened at the mix's own rate, depth and channel count")
    -- A device with a full queue refuses the buffer, and the sink records the shed buffer instead
    -- of claiming it played.
    local full = AudioSink.new({ device = { reason = function() return "" end,
        enqueue = function() return { ok = false, reason = "the audio device's queue has no free buffer" } end,
        free_buffer_count = function() return 0 end, is_playing = function() return false end,
        set_volume = function() return { ok = true } end, stop = function() end, release = function() end } })
    local shed = assert(full:feed({ 1, 2, 3, 4 }))
    assert(shed.ok == false and shed.undelivered == 4 and shed.reason ~= "",
        "a full audio queue was reported as played")
    assert(full:state().shed_buffers == 1 and full:state().delivered_samples == 0)
    -- A device with no free buffers but a working enqueue still plays; the free count is advisory.
    local engine_feed = assert(engine_sink:feed({ 0, 8190, 16380, DmgSynth.MAX_SAMPLE }))
    assert(engine_feed.ok and engine_feed.delivered == 4)
    local built = calls.sound_data[1]
    assert(built.sample_count == 4 and built.sample_rate == DmgSynth.SAMPLE_RATE
        and built.bit_depth == 16 and built.channels == 1,
        "the sample buffer was not built as samples first at the mix's own format")
    assert(#built.written == 4, "not every rendered sample reached the sample buffer")
    for index = 1, 4 do
        local expected = ({ 0, 8190, 16380, DmgSynth.MAX_SAMPLE })[index] / DmgSynth.MAX_SAMPLE
        assert(built.written[index].channel == 1, "a sample was written to a zero-based channel")
        assert(math.abs(built.written[index].value - expected) < 1e-9,
            string.format("sample %d was written as %.6f, not the normalized %.6f",
                index, built.written[index].value, expected))
    end
    assert(#calls.queued == 1 and calls.queued[1] == built, "the sample buffer was not queued")
    assert(calls.played, "the queueable source was never played, so the buffer would be silent")
    assert(calls.volume == 1, "the sink did not set its starting volume")
    -- Muting reaches the device as zero and unmuting restores the sink's own volume.
    assert(engine_sink:set_muted(true).ok and calls.volume == 0)
    assert(engine_sink:set_volume(0.5).ok and calls.volume == 0)
    assert(engine_sink:set_muted(false).ok and calls.volume == 0.5)
    assert(not engine_sink:set_volume(1.5) and not engine_sink:set_volume(-1))
    assert(engine_sink:state().muted == false and engine_sink:state().volume == 0.5)
    assert(assert(engine_sink:release()).ok and #calls.queued == 1)
    _G.love = previous_love

    -- love.audio absent while love.sound works is the gate's exact state: a sink, not a device.
    _G.love = { sound = { newSoundData = new_sound_data } }
    local sound_only = assert(AudioSink.new())
    assert(not sound_only:is_open() and sound_only:reason():find("love.audio", 1, true) ~= nil,
        "a build with love.sound but no love.audio reported a device")
    _G.love = { audio = { newQueueableSource = new_queueable_source } }
    local audio_only = assert(AudioSink.new())
    assert(not audio_only:is_open() and audio_only:reason() ~= "",
        "a build with love.audio but no love.sound reported a device")
    _G.love = previous_love

    -- The damage reaction's play_sfx reaches playback through the boundary the application
    -- injects, on a real attack slot hitting a real target. This is the leg that proves the
    -- runtime hands its id over rather than only recording it.
    local attack_device = recording_device()
    local attack_session = AudioSession.new({ rom = rom, sink = AudioSink.new({ device = attack_device }) })
    local frame = sword_frame_fixture()
    local runtime = AttackRuntime.new()
    runtime:configure({ attack_power = 20, attack_elements = 0, weapon_bonus_elements = 0,
        will_charge = 0 }, { next_byte = function() return 0 end },
        function() return { x = 64, y = 64 } end,
        function() return { ok = true, allowed = true } end,
        function(request_id) return attack_session:sound_effect(request_id) end)
    local victim = hit_target()
    assert(runtime:begin(frame, frame.programs[8], 3, { x = 2, y = 1, z = 4 }, { victim }))
    assert(runtime.last_hit_target == 7 and victim.damage_timer > 0,
        "the fixture attack never connected, so the damage reaction never ran")
    assert(count_log(attack_session:dispatch_log(), AudioSession.SOUND_EFFECT, Selftest.DAMAGE_SFX) == 1,
        "the damage reaction's sound request did not reach playback exactly once")
    for _ = 1, 8 do assert(attack_session:tick()) end
    assert(attack_session:state().delivered_samples > 0,
        "the damage reaction's sound never reached the device")

    -- A dispatch log is a bounded window, and its counters are not.
    local counted = AudioSession.new({ rom = rom, sink = AudioSink.new({ device = recording_device() }) })
    for _ = 1, AudioSession.REQUEST_HISTORY + 10 do
        assert(counted:sound_effect(Selftest.STATUS_SFX))
    end
    assert(#counted:dispatch_log() == AudioSession.REQUEST_HISTORY
        and counted:state().sound_effect_requests == AudioSession.REQUEST_HISTORY + 10,
        "the request log grew without bound or the lifetime counter was bounded with it")
    assert(assert(counted:release()).ok)

    return true
end

return Selftest
