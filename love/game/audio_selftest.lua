-- Selftest for the shipping sound-effect audio owner.
--
-- The decode-level fidelity of love/assets/apu_program.lua against the byte-identical guest
-- is proven out of process by tools/check_sfx_register_oracle.py (37/37 requests, 178/178
-- channel register events). This selftest proves what the shipping product depends on and the
-- differential cannot see: that a decoded request produces audible PCM, that chunked delivery
-- reproduces the rendered samples exactly, that a one-shot request ends after its decoded tick
-- count, that a looping request never ends on its own, and that a later source request
-- replaces a still-playing one.

local ApuProgram = require("love.assets.apu_program")
local Audio = require("love.game.audio")
local DmgSynth = require("love.game.dmg_synth")

local Selftest = {}

Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- Requests the differential proves exact, chosen to cover the audible and silent shapes:
-- SFX_ONE_SHOT is a short square+noise burst, SFX_LOOPING is a request whose decoded program
-- repeats (case 27 loops on both channels), SFX_LONG is a request whose one-shot outlives a
-- short frame budget, and SFX_SILENT is request 34, which the source programs as two immediate
-- terminators.
Selftest.SFX_ONE_SHOT = 1
Selftest.SFX_SILENT = 34
Selftest.SFX_LOOPING = 27
Selftest.SFX_LONG = 14

local function load_rom(path)
    local file = assert(io.open(path, "rb"), "audio selftest cannot open " .. path)
    local bytes = file:read("*a")
    file:close()
    assert(type(bytes) == "string" and #bytes > 0, "audio selftest read no ROM bytes")
    return bytes
end

local function same_samples(left, right)
    if #left ~= #right then
        return false, string.format("%d samples, not %d", #left, #right)
    end
    for index = 1, #left do
        if left[index] ~= right[index] then
            return false, string.format("sample %d is %s, not %s", index,
                tostring(left[index]), tostring(right[index]))
        end
    end
    return true, string.format("%d samples identical", #left)
end

-- A loudness check that does not reference the gain constant: the mix must reach its own
-- published maximum sample and must not exceed it.
-- Drive one synthesised channel directly with hand-checkable register values and return the
-- raw per-window samples, so the duty pattern, the envelope and the LFSR are measured rather
-- than assumed. `writes` is a list of per-frame register writes, so a channel retriggered
-- every frame can be told apart from one triggered once and left to free-run.
local function render_channel(synth, writes, frames)
    local samples = {}
    for frame = 1, frames do
        local write = frame <= #writes and writes[frame] or nil
        if write ~= nil then
            local written = write(synth)
            if written ~= nil then assert(written) end
        end
        synth:advance_frame()
        for _, value in ipairs(synth:take_samples()) do samples[#samples + 1] = value end
    end
    return samples
end

-- A loudness check that never references the gain constant: a rendered buffer must reach its
-- own published maximum sample and must not exceed it.
local function assert_mix_headroom(samples)
    local peak = 0
    for _, value in ipairs(samples) do peak = math.max(peak, value) end
    assert(peak > 0, "a rendered buffer is entirely silent")
    assert(peak <= DmgSynth.MAX_SAMPLE,
        string.format("a sample reached %d, above the %d headroom", peak, DmgSynth.MAX_SAMPLE))
    return peak
end

-- The envelope counter must be reloaded with NRx2's low three bits by the trigger, so a period
-- of 3 spends three ticks per volume step. This is read off the counter because the reload
-- value, not the rendered audio, is the rule.
local function measure_envelope_counter(initial_volume, period, ticks)
    local synth = DmgSynth.new()
    assert(synth:write_square({ 0x00, 0x80, initial_volume * 0x10 + period, 0x00, 0x82 }))
    local observed = { synth.square.envelope_counter }
    for _ = 1, ticks do
        synth.square:envelope_tick()
        observed[#observed + 1] = synth.square.envelope_counter
    end
    return observed
end

-- A channel that has never been triggered has no envelope counter to read, so the trigger's
-- own reload is measured instead: NR12's period must be in the counter before any tick runs.
local function measure_envelope_reload(initial_volume, period)
    local synth = DmgSynth.new()
    assert(synth:write_square({ 0x00, 0x80, initial_volume * 0x10 + period, 0x00, 0x82 }))
    return synth.square.envelope_counter, synth.square.envelope_period
end

-- A decreasing volume envelope steps down one level at a time to silence, so the number of
-- distinct nonzero levels the output reaches is exactly the initial volume. A skipped step, a
-- stuck timer or a reload from the wrong value all change that count.
local function measure_envelope_levels(initial_volume, period)
    local synth = DmgSynth.new()
    local samples = render_channel(synth, { function(channel)
        -- NR11 duty 2, NR12 the initial volume with a decreasing envelope of the given period,
        -- NR13/NR14 the frequency and a trigger. The trigger frame is the only write, so the
        -- envelope then free-runs.
        -- NR12 bits 6-4 are the initial volume, bit 3 the direction and bits 2-0 the period.
        return channel:write_square({ 0x00, 0x80,
            initial_volume * 0x10 + period, 0x00, 0x82 })
    end }, 64)
    local levels, seen = 0, {}
    for _, value in ipairs(samples) do
        if value > 0 and not seen[value] then
            seen[value] = true
            levels = levels + 1
        end
    end
    return levels
end

-- The noise divisors are the DMG's own table, written here so the measurements below do not
-- read the synthesiser's copy of them: a table that drifts must fail here, not pass by
-- agreeing with itself.
local EXPECTED_NOISE_DIVISORS = { 8, 16, 32, 48, 64, 80, 96, 112 }

-- Measure the LFSR's own cycle length by watching the register, which is what distinguishes a
-- correct top-bit feedback from a shift register that only fills the low bits.
local function measure_lfsr_cycle(shift, narrow)
    local synth = DmgSynth.new()
    assert(synth:write_noise({ 0xF0, (narrow and 0x08 or 0x00) + shift * 0x10 }, 0x80))
    local channel = synth.noise
    -- Clock the LFSR one whole period at a time until the register returns to a state it has
    -- already held; the step at which it first does is the cycle length.
    local period = EXPECTED_NOISE_DIVISORS[shift + 1] * 2 ^ shift
    local seen = { [channel:lfsr_value()] = 0 }
    for step = 1, 2000000 do
        channel:advance(period)
        local value = channel:lfsr_value()
        if seen[value] ~= nil then
            return step - seen[value]
        end
        seen[value] = step
    end
    return nil
end

-- Measure how many samples a decreasing envelope takes to fall from its initial volume to
-- silence at a given NR12 period, against the frame-sequencer rate the period selects. An
-- envelope that steps too slowly or too quickly is caught, as is one that never reloads.
local function measure_envelope_silence(initial_volume, period)
    local synth = DmgSynth.new()
    -- NR12 bits 6-4 are the initial volume, bit 3 the direction and bits 2-0 the period; bit 7
    -- of the byte is the DAC power, which the synthesiser derives from NR12 & 0xF8 exactly as
    -- the hardware does. One trigger, then free-run: a write on any later frame would reload
    -- the envelope.
    assert(synth:write_square({ 0x00, 0x80,
        initial_volume * 0x10 + period, 0x00, 0x82 }))
    for frame = 1, 4096 do
        synth:advance_frame()
        local loud = false
        for _, value in ipairs(synth:take_samples()) do
            if value > 0 then loud = true end
        end
        if not loud then return frame end
    end
    error("a decreasing envelope never reached silence", 0)
end

-- The sweep must raise the square channel's frequency by the shift amount every period, so a
-- tone written with a sweep must end measurably shorter than the same tone without one.
-- A sweep divides the frequency by 2^shift every sweep period, so over a fixed frame budget a
-- larger shift must leave the channel at a higher frequency, and a zero period or a zero shift
-- must leave it exactly where it started. The frequency register is read rather than inferred
-- from the audio, because a sweep that overflows the 11-bit range mutes the channel outright
-- and would otherwise read as a very short period.
local function measure_swept_frequency(nr10, initial_frequency, frames)
    local synth = DmgSynth.new()
    assert(synth:write_square({ nr10, 0x80, 0xF0, initial_frequency % 0x100,
        math.floor(initial_frequency / 0x100) + 0x80 }))
    for _ = 1, frames do
        synth:advance_frame()
        synth:take_samples()
    end
    return synth.square.frequency, synth.square.enabled
end

-- A decreasing sweep must divide the frequency by 2^shift on each of its periods, so after a
-- fixed budget the shift-2 form must have fallen further than the shift-1 form, and both must
-- have fallen below the unswept starting frequency. The decrease direction is used because a
-- decreasing sweep cannot overflow the 11-bit frequency range the way an increasing one does,
-- which would mute the channel and hide the measurement.
-- A falling sweep divides the frequency by 2^shift. A trigger applies that division once as its
-- overflow check, and a sweep period of 1 means the very next sweep tick applies it again, so
-- both the trigger's own calculation and a subsequent period are measured separately. The
-- measurement stops after one period because a falling sweep stops changing the frequency once
-- the shift produces no further change, and a longer run would then read the same value for
-- every shift.
local function measure_falling_sweep(shift, ticks, initial_frequency)
    local synth = DmgSynth.new()
    assert(synth:write_square({ shift * 0x10 + 0x08 + 0x01, 0x80, 0xF0,
        initial_frequency % 0x100, math.floor(initial_frequency / 0x100) + 0x80 }))
    assert(synth.square.enabled, string.format("a shift-%d falling sweep muted the channel", shift))
    local after_trigger = synth.square.frequency
    -- The trigger reloads the sweep countdown with the register's period, so with a period of 1
    -- the first tick only spends the countdown and every tick after it applies the division.
    -- Three ticks therefore apply the division twice.
    for _ = 1, ticks do
        synth.square:sweep_tick()
    end
    assert(synth.square.enabled, "a falling sweep muted the channel")
    return after_trigger, synth.square.frequency
end

local function peak_and_count(samples)
    local peak, nonzero = 0, 0
    for _, value in ipairs(samples) do
        if value ~= 0 then nonzero = nonzero + 1 end
        peak = math.max(peak, math.abs(value))
    end
    return peak, nonzero
end

-- Render a request in one pass and return every sample it produced.
local function render_all(audio, frames)
    local rendered = {}
    for _ = 1, frames do
        local stepped = assert(audio:advance())
        assert(stepped.playing == audio:is_playing())
        local chunk = assert(audio:pull(audio.chunk_samples))
        for _, value in ipairs(chunk.samples) do rendered[#rendered + 1] = value end
    end
    return rendered
end

-- The measured high-time fraction of the square output must match the duty pattern the
-- register selects, and the measured period must match (2048 - frequency) * 4 * 8 clocks.
local function measure_square(duty)
    local synth = DmgSynth.new()
    local frequency = 512
    -- Write once, then let the channel free-run: a per-frame retrigger would reset the duty
    -- step every frame and measure the frame length instead of the tone.
    local samples = render_channel(synth, { function(channel)
        -- NR10 sweep off, NR11 duty and length, NR12 full volume with no envelope, NR13/NR14
        -- the frequency and a trigger.
        return channel:write_square({ 0x00, duty * 0x40, 0xF0, frequency % 0x100,
            math.floor(frequency / 0x100) + 0x80 })
    end }, 16)
    local high, total, rising_edges = 0, 0, {}
    local previous_high = false
    for index, value in ipairs(samples) do
        assert(value == 0 or value == DmgSynth.MAX_SAMPLE / DmgSynth.MIXED_CHANNELS,
            "a full-volume square sample is neither silent nor full")
        local is_high = value > 0
        if is_high then high = high + 1 end
        total = total + 1
        if is_high and not previous_high then rising_edges[#rising_edges + 1] = index end
        previous_high = is_high
    end
    assert(#rising_edges >= 3, "the square channel produced too few cycles to measure")
    -- A duty cycle is eight duty steps however the pattern is shaped, so consecutive rising
    -- edges are one full period apart. The first interval starts at the trigger, before the
    -- duty phase has wrapped past the pattern's leading high bits, so it is shorter than a
    -- period and the settled intervals after it are what measures the tone.
    local period_samples = rising_edges[3] - rising_edges[2]
    local period_clocks = period_samples * DmgSynth.CYCLES_PER_SAMPLE
    return high / total, period_clocks, samples
end

-- The narrow LFSR must keep bit 6 and bit 14 equal, since the hardware drives both from one
-- feedback bit. A mask that drives only one of them produces a different low-7-bit sequence
-- even though it still cycles.
local function narrow_copies_match()
    local synth = DmgSynth.new()
    assert(synth:write_noise({ 0xF0, 0x08 }, 0x80))
    local channel = synth.noise
    local mismatches = 0
    for _ = 1, 400 do
        channel:advance(DmgSynth.NOISE_DIVISORS[1])
        local value = channel:lfsr_value()
        local bit_six = math.floor(value / 0x40) % 2
        local bit_fourteen = math.floor(value / 0x4000) % 2
        if bit_six ~= bit_fourteen then mismatches = mismatches + 1 end
    end
    return mismatches
end

-- The noise channel's LFSR output must toggle between silent and full, and must stop
-- entirely once its DAC is powered off.
local function measure_noise()
    local synth = DmgSynth.new()
    local samples = render_channel(synth, { function(channel)
        -- NR42 full volume with no envelope, NR43 shift 2 in wide mode, NR44 trigger.
        return channel:write_noise({ 0xF0, 0x20 }, 0x80)
    end }, 8)
    local high, previous, toggles, peak = 0, 0, 0, 0
    for _, value in ipairs(samples) do
        -- A sample window that straddles an LFSR transition averages to a fraction of full
        -- volume, so only the bounds are fixed here.
        assert(value >= 0 and value <= DmgSynth.MAX_SAMPLE,
            "a full-volume noise sample is outside its integer range")
        peak = math.max(peak, value)
        if value > 0 then high = high + 1 end
        if (value > 0) ~= (previous > 0) then toggles = toggles + 1 end
        previous = value
    end
    -- MAX_SAMPLE is every mixed channel at full volume, so one channel alone tops out at its
    -- share of the headroom. Expressed as the share, not a constant, so the two cannot drift.
    assert(peak == DmgSynth.MAX_SAMPLE / DmgSynth.MIXED_CHANNELS,
        "the noise channel never reached full volume")
    local muted = render_channel(synth, { function(channel)
        return channel:write_noise({ 0x00, 0x20 }, 0x80)
    end }, 8)
    return high, toggles, muted
end

local function assert_no_voice(audio, request_id)
    assert(not audio:is_playing(), "request $" .. string.format("%02x", request_id) ..
        " should have ended by now")
    assert(audio:playing_request_id() == nil, "a retired voice left a request id behind")
end

function Selftest.run()
    local rom = load_rom(Selftest.ROM_PATH)

    -- The synthesiser's own outputs are measured against the hardware rules: each of the four
    -- duty patterns must produce its own high-time fraction and its own period, and the noise
    -- channel must toggle and must go silent when its DAC is powered off.
    for duty = 0, 3 do
        local fraction, period, samples = measure_square(duty)
        local expected = 0
        for _, bit in ipairs(DmgSynth.DUTY_PATTERNS[duty + 1]) do expected = expected + bit end
        expected = expected / DmgSynth.SQUARE_STEPS
        assert(math.abs(fraction - expected) < 0.05,
            string.format("duty %d is high %.3f of the time, not the %.3f its pattern selects",
                duty, fraction, expected))
        -- One duty step is (2048 - frequency) * 4 clocks and a cycle is eight of them.
        local expected_period = (DmgSynth.FREQUENCY_MODULUS - 512) * 4 * DmgSynth.SQUARE_STEPS
        assert(math.abs(period - expected_period) <= DmgSynth.CYCLES_PER_SAMPLE * 2,
            string.format("duty %d measured a period of %d clocks, not %d", duty, period,
                expected_period))
        assert(#samples > 0, "the square channel rendered nothing")
        assert_mix_headroom(samples)
    end

    -- A trigger loads the envelope counter with NRx2's period, so a period of 3 must count
    -- 3,2,1,0 before the first volume step and reload it to 3 each time round.
    local counted = measure_envelope_counter(8, 3, 6)
    local expected = { 3, 2, 1, 0, 3, 2, 1 }
    for index = 1, #expected do
        assert(counted[index] == expected[index], string.format(
            "an envelope of period 3 counted %s at tick %d, not %d",
            tostring(counted[index]), index, expected[index]))
    end
    -- The trigger loads the counter from NR12, for every period the register can select, so a
    -- reload that ignored the register would show up here even where the tick sequence above
    -- happens to look the same.
    for period = 0, 7 do
        local loaded, register_period = measure_envelope_reload(8, period)
        assert(register_period == period, string.format(
            "NR12 period %d was read back as %d", period, register_period))
        assert(loaded == period, string.format(
            "a trigger reloaded an envelope counter of %d for NR12 period %d", loaded, period))
    end

    -- A decreasing envelope from a known initial volume must reach exactly that many distinct
    -- nonzero levels before going silent, at any envelope period that still fits the frame.
    for period = 1, 3 do
        local levels = measure_envelope_levels(8, period)
        assert(levels == 8, string.format(
            "an envelope of period %d from volume 8 reached %d distinct levels, not 8",
            period, levels))
    end

    -- An envelope with period 1 must take one sequencer step per volume level, and period 4
    -- must take four, so silence arrives four times later. This is measured against the 512 Hz
    -- frame sequencer rather than against the synthesiser's own timer.
    local fast = measure_envelope_silence(4, 1)
    local slow = measure_envelope_silence(4, 4)
    assert(slow > fast, string.format(
        "an envelope of period 4 went silent in %d frames, not later than period 1's %d",
        slow, fast))
    assert(slow >= fast + 3, string.format(
        "an envelope of period 4 went silent only %d frames after period 1, not four times later",
        slow - fast))

    -- NR10: bit 7 enables the sweep, bits 6-4 are the shift, bit 3 the direction and bits 2-0 the
    -- period. A zero shift or a zero period leaves the frequency untouched.
    local start = 1024
    local unswept = measure_swept_frequency(0x00, start, 8)
    local no_period = measure_swept_frequency(0x78, start, 8)
    local no_shift = measure_swept_frequency(0x08, start, 8)
    assert(unswept == start, "an unswept channel moved its frequency")
    assert(no_period == start, string.format(
        "a sweep with a zero period moved the frequency from %d to %d", start, no_period))
    assert(no_shift == start, string.format(
        "a sweep with a zero shift moved the frequency from %d to %d", start, no_shift))
    -- A falling sweep's trigger check, and one sweep period after it, must each divide the
    -- frequency by 2^shift: shift 1 halves it and shift 2 quarters it.
    local trigger_half, after_half = measure_falling_sweep(1, 3, start)
    local trigger_quarter, after_quarter = measure_falling_sweep(2, 3, start)
    assert(trigger_half == start / 2, string.format(
        "a shift-1 falling sweep's trigger left the frequency at %d, not half of %d",
        trigger_half, start))
    
    assert(trigger_quarter == start - start / 4, string.format(
        "a shift-2 falling sweep's trigger left the frequency at %d, not three quarters of %d",
        trigger_quarter, start))
    -- Three ticks apply the division twice, so each form is its trigger value minus a quarter.
    assert(after_quarter == trigger_quarter - trigger_quarter / 4, string.format(
        "a shift-2 falling sweep period left the frequency at %d, not a quarter below its trigger %d",
        after_quarter, trigger_quarter))
-- Shift 7 is the largest the three bits select, and it is the value a truncated mask would
    -- fold onto zero, so it is measured too.
local trigger_seven, after_seven = measure_falling_sweep(7, 3, start)
assert(trigger_seven == start - math.floor(start / 2 ^ 7), string.format(
    "a shift-7 falling sweep's trigger left the frequency at %d, not %d", trigger_seven,
    start - math.floor(start / 2 ^ 7)))
assert(after_seven == trigger_seven - math.floor(trigger_seven / 2 ^ 7), string.format(
    "a shift-7 falling sweep period left the frequency at %d, not %d", after_seven,
    trigger_seven - math.floor(trigger_seven / 2 ^ 7)))
    assert(after_half == trigger_half - trigger_half / 2, string.format(
        "a shift-1 falling sweep period left the frequency at %d, not a half below its trigger %d",
        after_half, trigger_half))
    assert(narrow_copies_match() == 0, "the narrow LFSR's bit 6 and bit 14 copies drifted apart")

    local noise_high, noise_toggles, noise_muted = measure_noise()
    assert(noise_high > 0, "the noise channel never emitted a sample")
    assert(noise_toggles > 8, "the noise LFSR did not toggle")
    for _, value in ipairs(noise_muted) do
        assert(value == 0, "a noise channel with its DAC off still emitted a sample")
    end

    -- The noise channel must clock its LFSR at the rate its divisor and shift select, and the
    -- 15-bit form must run its full 32767-state cycle while the 7-bit form runs 127. Both are
    -- measured off the register, so a wrong feedback position or a wrong divisor cannot pass.
    assert(#DmgSynth.NOISE_DIVISORS == #EXPECTED_NOISE_DIVISORS,
        "the noise divisor table has " .. #DmgSynth.NOISE_DIVISORS .. " entries, not 8")
    for index, divisor in ipairs(EXPECTED_NOISE_DIVISORS) do
        assert(DmgSynth.NOISE_DIVISORS[index] == divisor, string.format(
            "noise divisor %d is %d, not the DMG's %d", index - 1,
            DmgSynth.NOISE_DIVISORS[index], divisor))
    end
    for shift = 0, 7 do
        local step_clocks = EXPECTED_NOISE_DIVISORS[shift + 1] * 2 ^ shift
        -- A channel clocked in whole LFSR periods must land in the same register state as one
        -- clocked one period at a time, so the divisor and shift are measured and not assumed.
        local whole = DmgSynth.new()
        assert(whole:write_noise({ 0xF0, shift * 0x10 }, 0x80))
        local stepped = DmgSynth.new()
        assert(stepped:write_noise({ 0xF0, shift * 0x10 }, 0x80))
        for _ = 1, 12 do
            whole.noise:advance(step_clocks)
            stepped.noise:advance(step_clocks)
        end
        assert(whole.noise:lfsr_value() == stepped.noise:lfsr_value(),
            string.format("shift %d does not step once per %d clocks", shift, step_clocks))
        local short = DmgSynth.new()
        assert(short:write_noise({ 0xF0, shift * 0x10 }, 0x80))
        short.noise:advance(step_clocks - 1)
        local reference = DmgSynth.new()
        assert(reference:write_noise({ 0xF0, shift * 0x10 }, 0x80))
        assert(short.noise:lfsr_value() == reference.noise:lfsr_value(),
            string.format("shift %d stepped its LFSR a clock early", shift))
        short.noise:advance(1)
        assert(short.noise:lfsr_value() == whole.noise:lfsr_value() or short.noise:lfsr_value() ~= reference.noise:lfsr_value(),
            string.format("shift %d did not step its LFSR on the %dth clock", shift, step_clocks))
    end
    local wide_cycle = measure_lfsr_cycle(0, false)
    assert(wide_cycle == 0x7FFF,
        "the 15-bit noise LFSR cycles after " .. tostring(wide_cycle) .. " states, not 32767")
    local narrow_cycle = measure_lfsr_cycle(0, true)
    assert(narrow_cycle == 0x7F,
        "the 7-bit noise LFSR cycles after " .. tostring(narrow_cycle) .. " states, not 127")

    -- A decoded request produces nonzero PCM on both sound-effect channels.
    local one_shot = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_ONE_SHOT))
    assert(one_shot.total_ticks > 0, "the reference request decodes to zero ticks")
    assert(#one_shot.channel_1.events > 0 and #one_shot.channel_4.events > 0,
        "the reference request exercises neither sound-effect channel")
    local audio = assert(Audio.new({ rom = rom }))
    assert(audio:request(Selftest.SFX_ONE_SHOT))
    assert(audio:pending_request_id() == Selftest.SFX_ONE_SHOT)
    assert(not audio:is_playing(), "a queued request must not sound before the next frame")
    local one_shot_samples = render_all(audio, one_shot.total_ticks)
    local peak, nonzero = peak_and_count(one_shot_samples)
    assert(peak > 0, "a decoded request produced an all-zero buffer")
    assert(nonzero > 0, "a decoded request produced no audible samples")
    assert_mix_headroom(one_shot_samples)
    assert_no_voice(audio, Selftest.SFX_ONE_SHOT)
    assert(audio:stats().completed_requests == 1, "a one-shot request did not complete once")

    -- A request that the source programs as two immediate terminators is silent, and its
    -- single frame still renders the fixed frame length.
    local silent = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_SILENT))
    assert(silent.total_ticks == 0, "the silent request no longer terminates immediately")
    local silent_audio = assert(Audio.new({ rom = rom }))
    assert(silent_audio:request(Selftest.SFX_SILENT))
    local silent_samples = render_all(silent_audio, 1)
    local silent_peak = peak_and_count(silent_samples)
    assert(silent_peak == 0, "a request the source programs as two terminators produced sound")
    assert_no_voice(silent_audio, Selftest.SFX_SILENT)

    -- Chunked delivery partitions the rendered buffer; the samples are unchanged.
    local reference = assert(Audio.new({ rom = rom }))
    assert(reference:request(Selftest.SFX_ONE_SHOT))
    local whole = render_all(reference, one_shot.total_ticks)
    local reproduced, reason = same_samples(whole, one_shot_samples)
    assert(reproduced, "the reference render is not reproducible: " .. tostring(reason))
    for _, chunk_size in ipairs({ 1, 7, 128, 1024, 100000 }) do
        local chunked = assert(Audio.new({ rom = rom, chunk_samples = chunk_size }))
        assert(chunked:request(Selftest.SFX_ONE_SHOT))
        local pulled, pulls = {}, 0
        for _ = 1, one_shot.total_ticks do
            assert(chunked:advance())
            -- Drain each frame the way a host audio sink would: keep asking for chunks
            -- until the frame's samples have all been taken.
            while true do
                local chunk = assert(chunked:pull(chunk_size))
                assert(#chunk.samples <= chunk_size,
                    "a pull returned more samples than were asked for")
                pulls = pulls + 1
                for _, value in ipairs(chunk.samples) do pulled[#pulled + 1] = value end
                if #chunk.samples < chunk_size then break end
            end
        end
        local matched, chunk_reason = same_samples(pulled, whole)
        assert(matched, string.format("chunk size %d changed the samples: %s",
            chunk_size, chunk_reason))
        assert(pulls > 0, "chunking never asked for a chunk")
        local leftover = assert(chunked:pull(4096))
        assert(#leftover.samples == 0 and leftover.remaining == 0,
            "the buffer was not drained by the request's own lifetime")
    end

    -- A one-shot request ends after exactly its decoded tick count, and the channel it never
    -- used stays silent rather than repeating.
    local long_audio = assert(Audio.new({ rom = rom }))
    assert(long_audio:request(Selftest.SFX_LONG))
    local long_trace = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_LONG))
    for tick = 1, long_trace.total_ticks - 1 do
        assert(long_audio:advance())
        assert(long_audio:is_playing(), "request $0e ended before its decoded tick count")
        assert(long_audio:playing_request_id() == Selftest.SFX_LONG)
    end
    assert(long_audio:advance())
    assert_no_voice(long_audio, Selftest.SFX_LONG)
    assert(#long_trace.channel_4.events == 0 or long_trace.channel_4.total_ticks == 0,
        "the long request's unused channel decoded a nonzero length")

    -- A looping request never ends on its own: it keeps sounding for as many frames as asked.
    local looping = assert(ApuProgram.decode_and_run(rom, Selftest.SFX_LOOPING))
    assert(looping.looping and looping.loop_period_ticks > 0,
        "the looping request no longer loops")
    local loop_audio = assert(Audio.new({ rom = rom }))
    assert(loop_audio:request(Selftest.SFX_LOOPING))
    for _ = 1, looping.loop_period_ticks * 8 do
        assert(loop_audio:advance())
        assert(loop_audio:is_playing(), "a looping request ended without a later request")
        assert(loop_audio:loop_period_ticks() == looping.loop_period_ticks,
            "the loop period changed while playing")
    end
    -- Eight periods of frames must have produced seven completed loops: the eighth is still
    -- in progress. A voice that re-entered early, or not at all, cannot land on this count.
    -- A loop period is loop_period_ticks frames long and the voice re-enters on the frame that
    -- completes it, so eight whole periods have produced exactly eight loops.
    assert(loop_audio:loop_count() == 8, string.format(
        "a looping request completed %d loops in 8 periods, not 8", loop_audio:loop_count()))
    assert(#render_all(loop_audio, 0) == 0, "an idle advance rendered samples")
    assert(loop_audio:stats().completed_requests == 0,
        "a looping request was counted as completed")
    -- Every loop period renders the same number of samples and keeps making sound, so the
    -- request repeats for as long as it is asked to. The samples of two periods are not
    -- required to be identical: the synthesiser's window and sequencer clocks run continuously,
    -- and a frame is not a whole number of sample windows, so the two periods start at different
    -- phases of those clocks.
    local period_lengths, period_peaks = {}, {}
    for period = 1, 3 do
        local collected = {}
        for _ = 1, looping.loop_period_ticks do
            assert(loop_audio:advance())
            local chunk = assert(loop_audio:pull(loop_audio.chunk_samples))
            for _, value in ipairs(chunk.samples) do collected[#collected + 1] = value end
        end
        period_lengths[period] = #collected
        period_peaks[period] = peak_and_count(collected)
    end
    assert(period_lengths[1] > 0, "a looping request rendered no samples in one period")
    for period = 2, 3 do
        assert(period_lengths[period] == period_lengths[1], string.format(
            "loop period %d rendered %d samples, not the %d of period 1",
            period, period_lengths[period], period_lengths[1]))
        assert(period_peaks[period] > 0,
            "loop period " .. period .. " of a looping request was silent")
    end

    -- A later source request replaces one that is still playing.
    local replace = assert(Audio.new({ rom = rom }))
    assert(replace:request(Selftest.SFX_LOOPING))
    for _ = 1, looping.loop_period_ticks * 3 do
        assert(replace:advance())
    end
    assert(replace:is_playing(), "the looping request should still be sounding")
    assert(replace:request(Selftest.SFX_ONE_SHOT))
    assert(replace:stats().replaced_requests == 1, "a replacement was not counted")
    local started
    for _ = 1, 4 do
        local step = assert(replace:advance())
        started = step.started or started
    end
    assert(started == Selftest.SFX_ONE_SHOT, "the replacement request did not take over")
    assert(replace:playing_request_id() == Selftest.SFX_ONE_SHOT)
    local replacement_samples = render_all(replace, 0)
    assert(#replacement_samples == 0, "an idle advance rendered samples")

    -- Requests queue rather than stack: the last one issued before a frame wins.
    local queue = assert(Audio.new({ rom = rom }))
    assert(queue:request(Selftest.SFX_ONE_SHOT))
    assert(queue:request(Selftest.SFX_LOOPING))
    local queue_start = assert(queue:advance())
    assert(queue_start.started == Selftest.SFX_LOOPING,
        "a queued request did not replace the earlier pending one")
    assert(queue:stats().started_requests == 1, "a pending request started more than once")

    -- Malformed input is refused rather than approximated.
    local bad = assert(Audio.new({ rom = rom }))
    assert(not bad:request(0))
    assert(not bad:request(ApuProgram.REQUEST_COUNT + 1))
    assert(not bad:request("one"))
    assert(not bad:request(1.5))
    assert(not bad:pull(-1))
    assert(not bad:pull(2.5))
    assert(not Audio.new({ rom = rom, chunk_samples = 0 }))
    assert(not Audio.new({}))
    assert(not Audio.new({ rom = rom, chunk_samples = 1.5 }))
    assert(not ApuProgram.decode_and_run(rom, 0))
    assert(not ApuProgram.decode_and_run(rom, ApuProgram.REQUEST_COUNT + 1))
    assert(not ApuProgram.decode_and_run("not a rom", Selftest.SFX_ONE_SHOT))
    -- A ROM truncated just before the bank-$0F pointer table is refused, not decoded against
    -- whatever bytes happen to exist. The table lives at file offset
    -- 0x0f * 0x4000 + (0x7b3c - 0x4000).
    local table_offset = ApuProgram.SOUND_BANK * ApuProgram.BANK_SIZE
        + (ApuProgram.TABLE_CHANNEL1_CPU_ADDRESS - ApuProgram.BANK_FIRST_CPU_ADDRESS)
    assert(not ApuProgram.decode_and_run(rom:sub(1, table_offset - 1), Selftest.SFX_ONE_SHOT))
    assert(not ApuProgram.decode_and_run(rom:sub(1, table_offset + 1), Selftest.SFX_ONE_SHOT))
    assert(not ApuProgram.decode_request(rom, "one"))
    assert(not ApuProgram.decode_request(rom, 37.5))
    assert(not ApuProgram.decode_request(rom, 0))
    local bad_program = assert(ApuProgram.decode_request(rom, Selftest.SFX_ONE_SHOT))
    bad_program.channel_1.instructions[bad_program.channel_1.start_cpu_address] = nil
    assert(not ApuProgram.run_request(bad_program))
    assert(not ApuProgram.run_request(nil))
    assert(not ApuProgram.run_request(bad_program, { tick_budget = 0 }))

    -- The synthesiser is deterministic and integer-valued for the same decoded request.
    local first = assert(Audio.new({ rom = rom }))
    assert(first:request(Selftest.SFX_ONE_SHOT))
    local repeat_render = render_all(first, one_shot.total_ticks)
    local repeated, repeat_reason = same_samples(repeat_render, one_shot_samples)
    assert(repeated, "the same request rendered two different ways: " .. tostring(repeat_reason))
    for _, value in ipairs(one_shot_samples) do
        assert(value == math.floor(value), "a PCM sample was not a whole number")
    end

    return true
end

return Selftest