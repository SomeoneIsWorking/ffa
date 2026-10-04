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
-- The two voices share one WRAM byte, wSoundEffectDurationChannel1: musicChannel1SetDutyCycle
-- (0f:4640) and musicOpCodeSetChannel1StereoPan (0f:4657) both skip their register while a sound
-- effect is sounding, so the sound-effect voice reports its channel-1 duration to the music voice
-- each frame rather than each guessing at it.
--
-- A second set of bytes is shared the other way round. soundEffectRestoreChannel1 (0f:414d)
-- reads four WRAM bytes the music engine owns -- the duty, volume, restore-pitch and pan bytes at
-- $00:c124, $00:c128, $00:c1c9/$00:c1ca and $00:c12a -- and writes them back into the hardware's
-- channel-1 registers when a channel-1 program reaches its terminator (0f:4982). The music voice
-- publishes them and love/game/channel1_restore.lua owns the rule; this module decides WHEN, which
-- is the frame the terminator instruction is consumed, the same frame the guest consumes it on
-- (soundEffectPlayStep, 0f:4965).
--
-- PCM is rendered with love/game/dmg_synth.lua and handed out in caller-sized chunks.
-- Chunking never alters the samples: rendering is a pure function of the decoded program and
-- the frame count, and pull() only partitions the buffer it was given. The sum of the two voices
-- is limited to DmgSynth.MAX_SAMPLE, the mixer's own published headroom, because each voice
-- alone already reaches it.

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
        pending_channel_1_restore = false,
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

function Audio:_new_voice(request_id)
    local trace, trace_error = ApuProgram.decode_and_run(self.rom, request_id)
    if trace == nil then
        return failure(string.format("sound request $%02x: %s", request_id, trace_error))
    end
    self.started_requests = self.started_requests + 1
    -- 0f:4982: soundEffectPlayStep calls soundEffectRestoreChannel1 on the frame it consumes the
    -- channel-1 program terminator. ApuProgram.restore_tick is where that frame is derived; a
    -- channel 1 that loops never reaches its terminator, so it has no restore frame at all.
    local restore_tick, restore_tick_error = ApuProgram.restore_tick(trace)
    if restore_tick == nil and restore_tick_error ~= nil then
        return failure(restore_tick_error)
    end
    return {
        request_id = request_id,
        trace = trace,
        looping = trace.looping,
        loop_period_ticks = trace.loop_period_ticks,
        one_shot_ticks = trace.total_ticks,
        restore_tick = restore_tick,
        square_events = trace.channel_1.events,
        noise_events = trace.channel_4.events,
        square_cursor = 1,
        noise_cursor = 1,
        phase_tick = 0,
        frames = 0,
        loops = 0,
    }
end

function Audio:_apply_events(voice)
    local square = voice.square_events
    while voice.square_cursor <= #square
        and square[voice.square_cursor].start_tick == voice.phase_tick do
        local written, write_error = self.synth:write_square(square[voice.square_cursor].registers)
        if written == nil then return failure(write_error) end
        voice.square_cursor = voice.square_cursor + 1
    end
    local noise = voice.noise_events
    while voice.noise_cursor <= #noise
        and noise[voice.noise_cursor].start_tick == voice.phase_tick do
        local event = noise[voice.noise_cursor]
        local written, write_error = self.synth:write_noise(event.registers, event.trigger)
        if written == nil then return failure(write_error) end
        voice.noise_cursor = voice.noise_cursor + 1
    end
    return { ok = true }
end

function Audio:_append_samples()
    local produced = self.synth:take_samples()
    self:_mix(produced)
end

-- soundEffectRestoreChannel1 (0f:414d), run at the frame the guest runs it. The routine's five
-- WRAM inputs belong to the music engine, so with no music voice there is nothing to restore from
-- and nothing is written: the sound effect keeps its own channel-1 registers. That is narrower
-- than the source, which reads the same WRAM whether or not a song has run -- the guest writes
-- whatever the engine left there, which before any music is the guest's reset value, and this
-- product has no music engine at all in that state. The gap is named rather than filled with a
-- guess, and nothing here pretends the two match.
-- love/game/channel1_restore.lua turns the music voice's snapshot into the register bytes; neither
-- voice recomputes them.
--
-- The DMG has one hardware channel 1 and this product renders it from two synths, so the single
-- physical write reaches both owners: this voice's, so the frame that follows the terminator
-- renders with the restored registers exactly as the guest's does, and the music voice's, so the
-- music that the restore exists to un-mute keeps the register image the source leaves behind.
function Audio:_restore_channel_1()
    if self.music == nil then
        return { ok = true, restored = false,
            reason = "no music voice owns the channel-1 WRAM the restore reads ($00:c124, $00:c128,"
                .. " $00:c1c9, $00:c1ca, $00:c12a)" }
    end
    local restore, restore_error = Channel1Restore.apply(self.music:channel_1_restore_snapshot())
    if restore == nil then
        return failure(restore_error)
    end
    local written, write_error = self.synth:write_square(restore.registers)
    if written == nil then
        return failure(write_error)
    end
    local applied, apply_error = self.music:apply_channel_1_restore(restore)
    if applied == nil then
        return failure(apply_error)
    end
    self.channel_1_restores = self.channel_1_restores + 1
    return { ok = true, restored = true, registers = restore.registers,
        stereo_pan = restore.stereo_pan, sources = restore.sources }
end

-- Both voices already reach DmgSynth.MAX_SAMPLE on their own, so their sum is limited to the
-- mixer's own published headroom rather than left to wrap an int16.
local function limit(value)
    if value > DmgSynth.MAX_SAMPLE then return DmgSynth.MAX_SAMPLE end
    if value < -DmgSynth.MAX_SAMPLE then return -DmgSynth.MAX_SAMPLE end
    return value
end

function Audio:_mix(samples)
    for index = 1, #samples do
        self.buffer_tail = self.buffer_tail + 1
        self.buffer[self.buffer_tail] = limit((self.buffer[self.buffer_tail] or 0) + samples[index])
    end
end

-- wSoundEffectDurationChannel1, the byte musicChannel1SetDutyCycle (0f:4640) and
-- musicOpCodeSetChannel1StereoPan (0f:4657) both hold their register writes behind.
-- soundEffectPlayStep (0f:4965) leaves the counter nonzero for exactly the frames channel 1's
-- program is counting, which is what the decoded channel-1 tick count is, and a channel-1 loop
-- never stops counting.
function Audio:sound_effect_channel_1_duration()
    local voice = self.voice
    if voice == nil then return 0 end
    if voice.looping then return 1 end
    if voice.phase_tick < voice.trace.channel_1.total_ticks then return 1 end
    return 0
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
            return { ok = true, started = 0 }
        end
        local voice, voice_error = MusicVoice.new(self.rom, request_id,
            { chunk_samples = self.chunk_samples })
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
    local stepped, step_error = self.music:advance(self:sound_effect_channel_1_duration())
    if stepped == nil then
        self.music = nil
        return failure(step_error)
    end
    local chunk, pull_error = self.music:pull(self.chunk_samples)
    if chunk == nil then
        self.music = nil
        return failure(pull_error)
    end
    self:_mix(chunk.samples)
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
        -- soundEffectPlay (0f:493c) replaces the running program before soundEffectPlayStep runs, so
        -- a program that had not yet reached its terminator never restores.
        self.pending_channel_1_restore = false
        local voice, start_error = self:_new_voice(request_id)
        if voice == nil then
            self.voice = nil
            return failure(start_error)
        end
        self.voice = voice
        started = request_id
    end
    local music = self:_advance_music()
    if music == nil then
        return failure(music)
    end
    -- soundEffectPlayStep's channel-1 terminator branch (0f:4982) for the frame the previous voice
    -- ended on. That frame is this one, so the restore is written after the music's step for it
    -- (runSoundEngineReal runs musicPlayStep at 0f:403d and soundEffectPlayStep at 0f:4040) and
    -- before anything is rendered.
    local restored = nil
    if self.pending_channel_1_restore then
        local carried, carried_error = self:_restore_channel_1()
        if carried == nil then
            return failure(carried_error)
        end
        self.pending_channel_1_restore = false
        restored = carried.restored
    end
    local voice = self.voice
    if voice ~= nil then
        local applied, apply_error = self:_apply_events(voice)
        if applied == nil then
            return failure(apply_error)
        end
        -- The restore belongs to the frame the terminator instruction is consumed, which 0f:4982
        -- puts inside soundEffectPlayStep: written before the frame renders, not one later. The
        -- frame is cleared as it fires, so a looping voice restores once, on its terminator frame,
        -- and not again each period.
        if voice.restore_tick ~= nil and voice.restore_tick == voice.phase_tick then
            local restore_result, restore_error = self:_restore_channel_1()
            if restore_result == nil then
                return failure(restore_error)
            end
            voice.restore_tick = nil
            restored = restore_result.restored
        end
        self.synth:advance_frame()
        self:_append_samples()
        self.rendered_frames = self.rendered_frames + 1
        voice.frames = voice.frames + 1
        voice.phase_tick = voice.phase_tick + 1
        if voice.looping then
            -- The source's program repeats; re-enter the decoded period and re-apply the
            -- registers it starts with so the loop is identical to the first pass.
            if voice.phase_tick >= voice.loop_period_ticks then
                voice.phase_tick = 0
                voice.square_cursor = 1
                voice.noise_cursor = 1
                voice.loops = voice.loops + 1
            end
        elseif voice.phase_tick >= voice.one_shot_ticks then
            -- A one-shot voice's last register writes are on the frame before the terminator is
            -- consumed, so when the terminator is that last frame the restore belongs to the frame
            -- after this one. It is carried to that frame rather than pulled back into this one.
            if voice.restore_tick ~= nil and voice.restore_tick >= voice.one_shot_ticks then
                self.pending_channel_1_restore = true
            end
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