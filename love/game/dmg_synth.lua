-- Deterministic integer DMG sound synthesis from decoded APU channel register writes.
--
-- The register events come from love/assets/apu_program.lua, which ports FFA's bank-$0F
-- sound-effect engine (soundEffectPlayStep at 0f:4965 and its two instruction streams). This
-- module turns those register writes into PCM: channel 1 is the square channel (duty, volume
-- envelope, frequency sweep) and channel 4 is the noise channel (15/7-bit LFSR, volume
-- envelope).
--
-- The clock model is the DMG's: 4194304 clocks per second, one sound frame of 154 scanlines
-- at 456 clocks each, a 512 Hz frame sequencer for length and sweep, a 64 Hz envelope clock, and
-- one square duty step every (2048 - frequency) * 4 clocks. Output is sampled at SAMPLE_RATE by
-- averaging the channel outputs over each CYCLES_PER_SAMPLE window, which is integer arithmetic
-- throughout: no floating-point weights, no real-coefficient filters, and no dependence on
-- wall-clock time, host audio rate or frame pacing. The window is a whole number of clocks and
-- the accumulator is cleared at every boundary, so a stream's samples do not depend on where
-- that stream was split.
--
-- One FFA sound-effect tick is one game frame, because soundEffectPlayStep is called once per
-- frame from runSoundEngineReal (0f:4040). So an ApuProgram tick and this module's frame are
-- the same unit, and a request's PCM length follows from its decoded tick count.

local DmgSynth = {}

DmgSynth.CLOCK_HZ = 4194304
DmgSynth.SCANLINE_CLOCKS = 456
DmgSynth.FRAME_SCANLINES = 154
DmgSynth.FRAME_CLOCKS = DmgSynth.SCANLINE_CLOCKS * DmgSynth.FRAME_SCANLINES
DmgSynth.SAMPLE_RATE = 32768
DmgSynth.CYCLES_PER_SAMPLE = DmgSynth.CLOCK_HZ / DmgSynth.SAMPLE_RATE
DmgSynth.FRAME_SEQUENCER_HZ = 512
DmgSynth.CLOCKS_PER_SEQUENCER_STEP = DmgSynth.CLOCK_HZ / DmgSynth.FRAME_SEQUENCER_HZ
DmgSynth.MAX_VOLUME = 15
DmgSynth.SQUARE_STEPS = 8
DmgSynth.LENGTH_COUNTER_MAX = 64
-- The volume envelope runs at 64 Hz, i.e. once every eight 512 Hz frame-sequencer steps
-- (SameBoy decrements volume_countdown when its div_divider's low three bits are all set,
-- third_party/SameBoy/Core/apu.c:685). The counter is three bits wide and is reloaded from
-- NRx2's low three bits, so the register's period selects how many 64 Hz ticks each volume
-- step takes rather than scaling a fixed timer.
DmgSynth.ENVELOPE_HZ = 64
DmgSynth.ENVELOPE_SEQUENCER_DIVISOR = DmgSynth.FRAME_SEQUENCER_HZ / DmgSynth.ENVELOPE_HZ
DmgSynth.CLOCKS_PER_ENVELOPE_STEP = DmgSynth.CLOCK_HZ / DmgSynth.ENVELOPE_HZ
DmgSynth.ENVELOPE_COUNTER_MASK = 0x07
DmgSynth.DAC_ENABLE_MASK = 0xF8
DmgSynth.FREQUENCY_MODULUS = 2048
-- SameBoy's NR44 trigger handler loads zero into the noise LFSR
-- (third_party/SameBoy/Core/apu.c:2121), which is the reset value this model uses.
DmgSynth.NOISE_LFSR_RESET = 0
DmgSynth.LFSR_WIDE_MASK = 0x4000
DmgSynth.LFSR_NARROW_MASK = 0x4040
DmgSynth.LFSR_WIDE_CLEAR = 0xBFFF
DmgSynth.LFSR_NARROW_CLEAR = 0xBFBF
-- Divisor periods for NR43 bits 0-2, doubled once per unit of the shift in NR43 bits 4-6.
DmgSynth.NOISE_DIVISORS = { 8, 16, 32, 48, 64, 80, 96, 112 }
DmgSynth.DUTY_PATTERNS = {
    { 0, 0, 0, 0, 0, 0, 0, 1 },
    { 1, 0, 0, 0, 0, 0, 0, 1 },
    { 1, 0, 0, 0, 0, 1, 1, 1 },
    { 0, 1, 1, 1, 1, 1, 1, 0 },
}
-- Both sound-effect channels reach both stereo outputs in the source (0f:49b0 `or A, $11`
-- for channel 1 and 0f:4a05 `or A, $88` for channel 4), so one mono sum is the whole mix.
-- The DMG mixes FOUR channels; the product drives three of them (pulse 1, pulse 2 and the wave
-- channel), so the sum is scaled for three. Two channels of 0..15 scaled by 1092 filled int16,
-- and three would wrap, so the divisor is the channel count the product can actually enable.
-- MAX_SAMPLE is the loudest value the mix can emit with all three at full volume. It is the
-- published headroom the mixer is scaled to fill, and the selftest measures against it rather
-- than against the gain constant, so the two cannot drift apart unnoticed.
DmgSynth.MAX_SAMPLE = 32760
DmgSynth.MIXED_CHANNELS = 3
DmgSynth.MIX_GAIN = DmgSynth.MAX_SAMPLE / (DmgSynth.MAX_VOLUME * DmgSynth.MIXED_CHANNELS)
-- NR32's bits 5-6 select the level by shifting the four-bit sample: SameBoy Core/apu.c:1960 reads
-- the shift from {4,0,1,2}, so code 0 is shift 4 (silent), 1 is 0 (full), 2 is 1 (half), 3 is 2.
DmgSynth.WAVE_VOLUME_SHIFTS = { 4, 0, 1, 2 }
DmgSynth.LENGTH_STEPS = { 0, 2, 4, 6 }
-- Length and sweep are driven by the 512 Hz frame sequencer on its even steps.
DmgSynth.SWEEP_STEPS = { 2, 6 }

local function failure(message)
    return nil, message
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function contains(list, value)
    for _, entry in ipairs(list) do
        if entry == value then return true end
    end
    return false
end

local function bit_xor(left, right)
    return (left + right) % 2
end

-- Sixteen-bit band: mask the low sixteen bits of `value` with `mask`, both treated as plain
-- non-negative integers. The register and its masks stay inside sixteen bits by construction.
local function band(value, mask)
    local result, bit, remaining, remaining_mask = 0, 1, value, mask
    for _ = 0, 15 do
        if remaining % 2 == 1 and remaining_mask % 2 == 1 then result = result + bit end
        remaining = math.floor(remaining / 2)
        remaining_mask = math.floor(remaining_mask / 2)
        bit = bit * 2
    end
    return result
end

-- Sixteen-bit bor: set the bits `mask` names, leaving every other bit of `value` alone.
local function bor(value, mask)
    local result, bit, remaining, remaining_mask = 0, 1, value, mask
    for _ = 0, 15 do
        if remaining % 2 == 1 or remaining_mask % 2 == 1 then result = result + bit end
        remaining = math.floor(remaining / 2)
        remaining_mask = math.floor(remaining_mask / 2)
        bit = bit * 2
    end
    return result
end

-- One APU channel's register file, timer and envelope. The frame sequencer belongs to the
-- synth because the DMG has a single 512 Hz sequencer shared by all channels.
local Channel = {}
Channel.__index = Channel

function Channel.new(kind)
    local channel = setmetatable({ kind = kind, nr = { 0, 0, 0, 0, 0 } }, Channel)
    if kind == "square" then
        channel.frequency = 0
        channel.duty = 0
        channel.sweep_shadow = 0
        channel.sweep_period = 0
        channel.sweep_shift = 0
        channel.sweep_direction = 0
        channel.sweep_enabled = false
        channel.sweep_counter = 0
    elseif kind == "wave" then
        channel.frequency = 0
        channel.shift = 4
        channel.position = 0
        channel.sample_byte = 0
        channel.sample_countdown = 0
        channel.wave_ram = {}
    else
        channel.narrow = false
        channel.shift = 0
        channel.lfsr = DmgSynth.NOISE_LFSR_RESET
    end
    channel.enabled = false
    channel.dac_enabled = false
    channel.timer = DmgSynth.CLOCKS_PER_SEQUENCER_STEP
    channel.length_reload = DmgSynth.LENGTH_COUNTER_MAX
    channel.length_counter = 0
    channel.length_enabled = false
    channel.duty_step = 0
    channel.volume = 0
    channel.envelope_initial = 0
    channel.envelope_period = 0
    channel.envelope_direction = 0
    channel.envelope_counter = 0
    return channel
end

function Channel:write_register(index, value)
    if not is_byte(index) or index < 1 or index > #self.nr then
        return failure(string.format("channel %s has no register %s", self.kind, tostring(index)))
    end
    if not is_byte(value) then
        return failure(string.format("channel %s register %d was given %s, not a byte",
            self.kind, index, tostring(value)))
    end
    self.nr[index] = value
    if self.kind == "square" then
        self:_square_write(index, value)
    elseif self.kind == "wave" then
        self:_wave_write(index, value)
    else
        self:_noise_write(index, value)
    end
    return { ok = true }
end

-- Channel 3, ported from SameBoy Core/apu.c. NR30's bit 7 is the DAC enable and its bits 5-6 are
-- the length reload; NR32's bits 5-6 select the output level through the shift table at apu.c:1960
-- ({4,0,1,2}), where shift 4 silences a 4-bit sample entirely; NR34's bit 7 triggers and bit 6
-- enables the length counter.
function Channel:_wave_write(index, value)
    if index == 1 then
        self.dac_enabled = value >= 0x80
        self.length_reload = (256 - (value % 64) * 2) % 256
        if not self.dac_enabled then
            self.enabled = false
        end
    elseif index == 3 then
        self.shift = DmgSynth.WAVE_VOLUME_SHIFTS[math.floor(value / 32) % 4 + 1]
    elseif index == 4 then
        -- NR33 carries the low eight bits of the 11-bit frequency; the high three live in NR34.
        self.frequency = self.frequency - self.frequency % 0x100 + value
    elseif index == 5 then
        self.frequency = self.frequency % 0x400 + (value % 8) * 0x100
        self.length_enabled = math.floor(value / 64) % 2 == 1
        if math.floor(value / 128) % 2 == 1 then
            self:_trigger()
        end
    end
end

-- The 16-byte wave RAM, written through the address bus at apu.c:880. A read while the channel is
-- active reloads the current byte (apu.c:1128); this model exposes the RAM but does not model the
-- read side, because no FFA music opcode reads it.
function Channel:write_wave_ram(offset, value)
    if self.kind ~= "wave" then
        return failure("only the wave channel owns wave RAM")
    end
    if not is_byte(offset) or offset < 0 or offset > 0x0F then
        return failure("wave RAM offset must be one of sixteen bytes")
    end
    if not is_byte(value) then
        return failure("wave RAM byte must be an unsigned byte")
    end
    self.wave_ram[offset + 1] = value
    return { ok = true }
end

function Channel:_square_write(index, value)
    if index == 1 then
        -- NR10: sweep. A write reloads the shadow frequency and restarts the sweep countdown.
        -- NR10: bit 7 enables the sweep, bits 6-4 are the shift amount, bit 3 is the direction
        -- (1 = decrease) and bits 2-0 the sweep period.
        self.sweep_period = value % 8
        self.sweep_shift = math.floor(value / 0x10) % 8
        self.sweep_direction = math.floor(value / 8) % 2
        self.sweep_enabled = self.sweep_period ~= 0 and self.sweep_shift ~= 0
        self.sweep_shadow = self.frequency
        self.sweep_counter = self.sweep_period
    elseif index == 2 then
        -- NR11: duty pattern in bits 7-6, length reload in bits 5-0.
        self.duty = math.floor(value / 0x40) % 4
        self.length_reload = DmgSynth.LENGTH_COUNTER_MAX - (value % 0x40)
    elseif index == 3 then
        -- NR12: volume envelope. Bit 7 powers the DAC; clearing it mutes the channel.
        self:_write_envelope(value)
    elseif index == 4 then
        -- NR13: the low eight bits of the 11-bit frequency.
        self.frequency = self.frequency % 0x100 + value
    elseif index == 5 then
        -- NR14: top three frequency bits, length enable (bit 6) and trigger (bit 7).
        self.frequency = self.frequency % 0x100 + (value % 8) * 0x100
        self.length_enabled = math.floor(value / 0x40) % 2 == 1
        if math.floor(value / 0x80) % 2 == 1 then
            self:_trigger()
        end
    end
end

function Channel:_noise_write(index, value)
    if index == 1 then
        -- NR42: volume envelope and the DAC power bit.
        self:_write_envelope(value)
    elseif index == 2 then
        -- NR43: LFSR width in bit 3, shift amount in bits 6-4.
        self.narrow = math.floor(value / 8) % 2 == 1
        self.shift = math.floor(value / 0x10) % 8
    elseif index == 3 then
        -- NR44: length enable (bit 6) and trigger (bit 7). Channel 4's source play
        -- instruction writes $80 (0f:49ff), a bare trigger, so its length counter never
        -- stops the channel; the model is kept general rather than special-cased.
        self.length_enabled = math.floor(value / 0x40) % 2 == 1
        if math.floor(value / 0x80) % 2 == 1 then
            self:_trigger()
        end
    end
end

function Channel:_write_envelope(value)
    self.envelope_period = value % 8
    self.envelope_direction = math.floor(value / 8) % 2
    self.envelope_initial = math.floor(value / 0x10)
    -- The DAC power test is NRx2 & 0xF8, not the top bit: SameBoy disables the DAC on
    -- `(value & 0xF8) == 0` (third_party/SameBoy/Core/apu.c:1780), so an initial volume below
    -- 8 with no direction bit still leaves the DAC powered and audible.
    self.dac_enabled = band(value, DmgSynth.DAC_ENABLE_MASK) ~= 0
end

function Channel:_timer_period()
    if self.kind == "square" then
        return (DmgSynth.FREQUENCY_MODULUS - self.frequency) * 4
    end
    if self.kind == "wave" then
        -- apu.c:989 reloads the countdown with sample_length ^ $7ff, where sample_length is
        -- (2048 - frequency) * 2. The wave channel's period is twice the square's per-step period
        -- because it advances one of 32 nibbles rather than one of 8 duty steps.
        return math.max(2, (DmgSynth.FREQUENCY_MODULUS - self.frequency) * 2)
    end
    return DmgSynth.NOISE_DIVISORS[self.shift + 1] * 2 ^ self.shift
end

function Channel:_trigger()
    -- A trigger powers the channel, reloads the phase, the length counter, the envelope timer
    -- and the envelope volume, and runs the sweep overflow check.
    self.enabled = self.dac_enabled
    if self.kind == "wave" then
        -- The wave channel has no envelope or sweep: a trigger only resets the length counter and
        -- the sample position, and reloads the countdown from the frequency.
        self.timer = math.max(2, (DmgSynth.FREQUENCY_MODULUS - self.frequency) * 2)
        self.position = 0
        self.sample_byte = self.wave_ram[1] or 0
        if self.length_counter == 0 then
            self.length_counter = self.length_reload
        end
        return
    end
    self.timer = self:_timer_period()
    self.volume = self.envelope_initial
    self.envelope_counter = self.envelope_period
    if self.kind == "square" then
        self.duty_step = 0
        self.sweep_shadow = self.frequency
        self.sweep_counter = self.sweep_period
        if self.length_counter == 0 then
            self.length_counter = self.length_reload
        end
        if self.sweep_enabled then
            local delta = math.floor(self.sweep_shadow / 2 ^ self.sweep_shift)
            local swept = self.sweep_direction == 0 and self.sweep_shadow + delta
                or self.sweep_shadow - delta
            if swept > DmgSynth.FREQUENCY_MODULUS - 1 then
                self.enabled = false
            elseif swept >= 0 then
                self.frequency = swept
            end
        end
    else
        self.lfsr = DmgSynth.NOISE_LFSR_RESET
        if self.length_counter == 0 then
            self.length_counter = self.length_reload
        end
    end
end

function Channel:advance(clocks)
    local remaining = clocks
    while remaining > 0 do
        local step = math.min(self.timer, remaining)
        self.timer = self.timer - step
        remaining = remaining - step
        if self.timer <= 0 then
            self.timer = self:_timer_period()
            if self.kind == "square" then
                self.duty_step = (self.duty_step + 1) % DmgSynth.SQUARE_STEPS
            elseif self.kind == "wave" then
                -- apu.c:990-993: the position advances by one and wraps at 32, and the byte read
                -- is wave RAM at position >> 1.
                self.position = (self.position + 1) % 32
                self.sample_byte = self.wave_ram[math.floor(self.position / 2) + 1] or 0
            else
                self:_clock_lfsr()
            end
        end
    end
end

function Channel:_clock_lfsr()
    -- SameBoy's step_lfsr (third_party/SameBoy/Core/apu.c:797) is the behaviour this model
    -- ports: the taps are bits 0 and 1, the xor is INVERTED before it is fed back, the wide
    -- form feeds bit 14, the narrow form selected by NR43 bit 3 feeds both bit 6 and bit 14,
    -- and the DAC reads bit 0 un-inverted. The inversion therefore lives here and nowhere else.
    local xor = bit_xor(self.lfsr % 2, math.floor(self.lfsr / 2) % 2)
    local feedback = 1 - xor
    local set_mask, clear_mask
    if self.narrow then
        set_mask, clear_mask = DmgSynth.LFSR_NARROW_MASK, DmgSynth.LFSR_NARROW_CLEAR
    else
        set_mask, clear_mask = DmgSynth.LFSR_WIDE_MASK, DmgSynth.LFSR_WIDE_CLEAR
    end
    self.lfsr = math.floor(self.lfsr / 2)
    -- Set and clear are bit operations, never additions: the shifted register can already hold
    -- the narrow mode's low top bit, and an addition there would carry into the wrong place.
    if feedback == 1 then
        self.lfsr = bor(self.lfsr, set_mask)
    else
        self.lfsr = band(self.lfsr, clear_mask)
    end
end

function Channel:length_tick()
    if not self.length_enabled or self.length_counter == 0 then return end
    self.length_counter = self.length_counter - 1
    if self.length_counter == 0 then
        self.enabled = false
    end
end

function Channel:sweep_tick()
    if not self.sweep_enabled or self.sweep_period == 0 then return end
    if self.sweep_counter > 0 then
        self.sweep_counter = self.sweep_counter - 1
        return
    end
    self.sweep_counter = self.sweep_period - 1
    local delta = math.floor(self.sweep_shadow / 2 ^ self.sweep_shift)
    if delta == 0 then return end
    local swept = self.sweep_direction == 0 and self.sweep_shadow + delta
        or self.sweep_shadow - delta
    if swept > DmgSynth.FREQUENCY_MODULUS - 1 or swept < 0 then
        self.enabled = false
        return
    end
    self.sweep_shadow = swept
    self.frequency = swept
end

-- One 64 Hz envelope tick: the three-bit counter decrements and wraps, and a wrap with a
-- nonzero period moves the volume one step in the register's direction. A zero period still
-- counts down but never moves the volume, which is the hardware's behaviour and the reason the
-- register's low three bits are a period rather than a divider.
function Channel:envelope_tick()
    if self.envelope_period == 0 then
        -- A zero period means no envelope: the volume never moves after the trigger's reload.
        self.envelope_counter = 0
        return
    end
    if self.envelope_counter > 0 then
        self.envelope_counter = self.envelope_counter - 1
        return
    end
    local step = self.envelope_direction == 0 and -1 or 1
    local volume = self.volume + step
    if volume < 0 or volume > DmgSynth.MAX_VOLUME then
        volume = self.envelope_initial
    end
    self.volume = volume
    self.envelope_counter = self.envelope_period
end

-- The raw LFSR register, for a caller that needs to see the sequence rather than the mixed
-- audio (the selftest measures the noise channel's cycle length with it).
function Channel:lfsr_value()
    return self.lfsr
end

function Channel:sample()
    if not self.enabled then return 0 end
    if self.kind == "wave" then
        -- apu.c:445-455: the low nibble when the position is odd, the high nibble when it is even,
        -- each shifted right by the level shift. A shift of 4 silences a four-bit sample.
        local nibble = self.position % 2 == 1 and (self.sample_byte % 16)
            or math.floor(self.sample_byte / 16)
        return math.floor(nibble / 2 ^ self.shift)
    end
    if self.volume <= 0 then return 0 end
    if self.kind == "square" then
        return DmgSynth.DUTY_PATTERNS[self.duty + 1][self.duty_step + 1] * self.volume
    end
    -- The noise DAC emits bit 0 of the LFSR; the register's inversion is applied in _clock_lfsr.
    return self.lfsr % 2 == 1 and self.volume or 0
end

DmgSynth.__index = DmgSynth

function DmgSynth.new()
    return setmetatable({
        square = Channel.new("square"),
        -- The DMG has two pulse channels. A sound effect uses channel 1 and channel 4; music uses
        -- channel 1, channel 2 and the wave channel, so both pulse channels exist and the sound
        -- effect's own use of `square` (channel 1) is unchanged.
        square2 = Channel.new("square"),
        wave = Channel.new("wave"),
        noise = Channel.new("noise"),
        sequencer_clocks = 0,
        sequencer_step = 0,
        envelope_clocks = 0,
        sample_clocks = 0,
        sample_sum = 0,
        samples = {},
        frames = 0,
    }, DmgSynth)
end

function DmgSynth:write_square(registers)
    for index = 1, #registers do
        local written, write_error = self.square:write_register(index, registers[index])
        if written == nil then return failure(write_error) end
    end
    return { ok = true }
end

-- Channel 3's five registers are NR30..NR34 and its wave RAM is a separate sixteen-byte window, so
-- the register block and the RAM are two calls.
function DmgSynth:write_wave(registers, trigger)
    for index = 1, #registers do
        local written, write_error = self.wave:write_register(index, registers[index])
        if written == nil then return failure(write_error) end
    end
    if trigger ~= nil then
        local written, write_error = self.wave:write_register(5, trigger)
        if written == nil then return failure(write_error) end
    end
    return { ok = true }
end

function DmgSynth:write_wave_ram(bytes)
    if type(bytes) ~= "string" or #bytes ~= 16 then
        return failure("wave RAM is sixteen bytes")
    end
    for offset = 0, 15 do
        local written, write_error = self.wave:write_wave_ram(offset, bytes:byte(offset + 1))
        if written == nil then return failure(write_error) end
    end
    return { ok = true }
end

-- A channel-4 play instruction writes NR42, NR43 and then NR44 = $80 (0f:49f9/0f:49fc/0f:49ff),
-- so the trigger byte travels beside the two copied register bytes.
function DmgSynth:write_noise(registers, trigger)
    for index = 1, #registers do
        local written, write_error = self.noise:write_register(index, registers[index])
        if written == nil then return failure(write_error) end
    end
    if trigger ~= nil then
        local written, write_error = self.noise:write_register(3, trigger)
        if written == nil then return failure(write_error) end
    end
    return { ok = true }
end

function DmgSynth:_sequencer_tick()
    self.sequencer_step = (self.sequencer_step + 1) % 8
    if contains(DmgSynth.LENGTH_STEPS, self.sequencer_step) then
        self.square:length_tick()
        self.noise:length_tick()
    end
    if contains(DmgSynth.SWEEP_STEPS, self.sequencer_step) then
        self.square:sweep_tick()
    end
    end

-- The envelope has its own 64 Hz clock, one eighth of the frame-sequencer rate, so it is
-- driven from the same accumulator rather than from the sequencer's eight-step pattern.
function DmgSynth:_envelope_tick()
    self.square:envelope_tick()
    self.noise:envelope_tick()
end

function DmgSynth:_accumulate(clocks)
    local remaining = clocks
    while remaining > 0 do
        local until_sample = DmgSynth.CYCLES_PER_SAMPLE - self.sample_clocks
        local until_sequencer = DmgSynth.CLOCKS_PER_SEQUENCER_STEP - self.sequencer_clocks
        local until_envelope = DmgSynth.CLOCKS_PER_ENVELOPE_STEP - self.envelope_clocks
        local step = math.min(math.min(math.min(until_sample, until_sequencer), until_envelope),
            remaining)
        self.square:advance(step)
        self.square2:advance(step)
        self.wave:advance(step)
        self.noise:advance(step)
        self.sample_sum = self.sample_sum + (self.square:sample() + self.square2:sample()
            + self.wave:sample() + self.noise:sample()) * step
        self.sample_clocks = self.sample_clocks + step
        self.sequencer_clocks = self.sequencer_clocks + step
        self.envelope_clocks = self.envelope_clocks + step
        remaining = remaining - step
        if self.sequencer_clocks >= DmgSynth.CLOCKS_PER_SEQUENCER_STEP then
            self.sequencer_clocks = 0
            self:_sequencer_tick()
        end
        if self.envelope_clocks >= DmgSynth.CLOCKS_PER_ENVELOPE_STEP then
            self.envelope_clocks = 0
            self:_envelope_tick()
        end
        if self.sample_clocks >= DmgSynth.CYCLES_PER_SAMPLE then
            self.sample_clocks = 0
            self.samples[#self.samples + 1] =
                math.floor(self.sample_sum / DmgSynth.CYCLES_PER_SAMPLE) * DmgSynth.MIX_GAIN
            self.sample_sum = 0
        end
    end
end

function DmgSynth:advance_frame()
    self:_accumulate(DmgSynth.FRAME_CLOCKS)
    self.frames = self.frames + 1
    return self.frames
end

function DmgSynth:sample_count()
    return #self.samples
end

-- The samples rendered so far. The caller reads them through take_samples, which empties the
-- buffer, so a playback owner can deliver them in chunks without holding two copies.
function DmgSynth:take_samples()
    local samples = self.samples
    self.samples = {}
    return samples
end

return DmgSynth