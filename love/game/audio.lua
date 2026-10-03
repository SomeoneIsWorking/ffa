-- Playback owner for FFA sound effects.
--
-- love/assets/apu_program.lua decodes the bank-$0F sound-effect programs and love/game/dmg_synth.lua
-- turns their register writes into PCM. This module owns what happens to a decoded request in
-- the shipping product: the request queue, the single active voice, the per-frame lifecycle
-- and chunked PCM delivery. The lifecycle rules are the source's:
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
--
-- PCM is rendered with love/game/dmg_synth.lua and handed out in caller-sized chunks.
-- Chunking never alters the samples: rendering is a pure function of the decoded program and
-- the frame count, and pull() only partitions the buffer it was given.

local ApuProgram = require("love.assets.apu_program")
local DmgSynth = require("love.game.dmg_synth")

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
        buffer = {},
        buffer_head = 1,
        buffer_tail = 0,
        rendered_frames = 0,
        started_requests = 0,
        completed_requests = 0,
        replaced_requests = 0,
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
    return {
        request_id = request_id,
        trace = trace,
        looping = trace.looping,
        loop_period_ticks = trace.loop_period_ticks,
        one_shot_ticks = trace.total_ticks,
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
    for index = 1, #produced do
        self.buffer_tail = self.buffer_tail + 1
        self.buffer[self.buffer_tail] = produced[index]
    end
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
    local voice = self.voice
    if voice ~= nil then
        local applied, apply_error = self:_apply_events(voice)
        if applied == nil then
            return failure(apply_error)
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
            self.voice = nil
            self.completed_requests = self.completed_requests + 1
        end
    end
    return { ok = true, started = started, playing = self:is_playing() }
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
        pending_samples = self:pending_samples(),
    }
end

return Audio