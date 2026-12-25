-- The Game Boy's sound chip: register writes in, samples out. love/assets/apu_program.lua (effects) and
-- love/game/music_player.lua (songs) decide which registers are written when; one frame of theirs is one frame here.
--
-- The rules are the DMG's, and tools/check_sound.py compares what is heard with the original in SameBoy (issue 0254). Each sample is the mean of the channels over its clocks, with the
-- console's own high-pass after it.
local DmgSynth = {}
DmgSynth.__index = DmgSynth

DmgSynth.CLOCK_HZ = 4194304
DmgSynth.FRAME_CLOCKS = 456 * 154
DmgSynth.SAMPLE_RATE = 32768
DmgSynth.CYCLES_PER_SAMPLE = DmgSynth.CLOCK_HZ / DmgSynth.SAMPLE_RATE
-- Length, sweep and envelope are clocked by a 512 Hz sequencer: length on every even step, sweep on 2 and 6, the envelope on 7.
DmgSynth.CLOCKS_PER_SEQUENCER_STEP = DmgSynth.CLOCK_HZ / 512
DmgSynth.MAX_VOLUME = 15
-- The mix is scaled so that three channels at their loudest fit: a song has no noise, an effect only channels 1 and 4.
DmgSynth.MAX_SAMPLE = 32760
DmgSynth.MIXED_CHANNELS = 3
DmgSynth.MIX_GAIN = DmgSynth.MAX_SAMPLE / (DmgSynth.MAX_VOLUME * DmgSynth.MIXED_CHANNELS)
-- What a capacitor keeps of its charge in one clock.
DmgSynth.CHARGE_KEPT = 0.999958
DmgSynth.NOISE_DIVISORS = { 8, 16, 32, 48, 64, 80, 96, 112 } -- NR43 bits 0-2, doubled once per unit of bits 4-7
DmgSynth.DUTY_PATTERNS = { { 0, 0, 0, 0, 0, 0, 0, 1 }, { 1, 0, 0, 0, 0, 0, 0, 1 }, { 1, 0, 0, 0, 0, 1, 1, 1 }, { 0, 1, 1, 1, 1, 1, 1, 0 } }
DmgSynth.WAVE_DIVISORS = { [0] = 0, 1, 0.5, 0.25 } -- NR32 bits 5-6: silent, whole, half, a quarter

local FREQUENCIES = 2048
local floor, min = math.floor, math.min
local KEPT = DmgSynth.CHARGE_KEPT ^ DmgSynth.CYCLES_PER_SAMPLE

local function is_byte(value) return type(value) == "number" and value == floor(value) and value >= 0 and value <= 0xFF end
local function bits(value, from, count) return floor(value / 2 ^ from) % 2 ^ count end

-- A channel's registers are numbered from 1 as NRx0 to NRx4, but for noise, whose three are NR42, NR43 and NR44.
local Channel = {}
Channel.__index = Channel
local REGISTERS = { square = { "sweep", "duty", "envelope", "low", "high" }, wave = { "power", "length", "level", "low", "high" }, noise = { "envelope", "noise", "high" } }

function Channel.new(kind)
    return setmetatable({ kind = kind, registers = REGISTERS[kind], nr = kind == "noise" and { 0, 0, 0 } or { 0, 0, 0, 0, 0 },
        enabled = false, dac = false, timer = 8, frequency = 0, position = 0, volume = 0, full_length = kind == "wave" and 256 or 64,
        length = 0, length_enabled = false, envelope_initial = 0, envelope_rising = false, envelope_period = 0, envelope_timer = 0,
        sweep_period = 0, sweep_falling = false, sweep_shift = 0, sweep_timer = 0, sweep_shadow = 0, sweep_on = false,
        duty = 1, level = 0, wave_ram = {}, lfsr = 0, divisor = 8, noise_shift = 0, narrow = false }, Channel)
end

local WRITE = {}

function WRITE.sweep(channel, value)
    channel.sweep_period, channel.sweep_falling, channel.sweep_shift = bits(value, 4, 3), bits(value, 3, 1) == 1, bits(value, 0, 3)
end

function WRITE.duty(channel, value) channel.duty, channel.length = bits(value, 6, 2) + 1, 64 - bits(value, 0, 6) end

function WRITE.envelope(channel, value)
    channel.envelope_initial, channel.envelope_rising, channel.envelope_period = bits(value, 4, 4), bits(value, 3, 1) == 1, bits(value, 0, 3)
    channel.dac = value >= 8
    if not channel.dac then channel.enabled = false end
end

function WRITE.power(channel, value)
    channel.dac = value >= 0x80
    if not channel.dac then channel.enabled = false end
end

function WRITE.length(channel, value) channel.length = 256 - value end
function WRITE.level(channel, value) channel.level = DmgSynth.WAVE_DIVISORS[bits(value, 5, 2)] end
function WRITE.low(channel, value) channel.frequency = channel.frequency - channel.frequency % 0x100 + value end

function WRITE.noise(channel, value)
    channel.noise_shift, channel.narrow, channel.divisor = bits(value, 4, 4), bits(value, 3, 1) == 1, DmgSynth.NOISE_DIVISORS[bits(value, 0, 3) + 1]
end

function WRITE.high(channel, value)
    if channel.kind ~= "noise" then channel.frequency = channel.frequency % 0x100 + bits(value, 0, 3) * 0x100 end
    channel.length_enabled = bits(value, 6, 1) == 1
    if value >= 0x80 then channel:trigger() end
end

function Channel:write_register(index, value)
    local register = self.registers[index]
    if not register then return nil, string.format("channel %s has no register %s", self.kind, tostring(index)) end
    if not is_byte(value) then return nil, string.format("channel %s register %d was given %s, not a byte", self.kind, index, tostring(value)) end
    self.nr[index] = value
    WRITE[register](self, value)
    return { ok = true }
end

function Channel:write_wave_ram(offset, value)
    if self.kind ~= "wave" then return nil, "only the wave channel owns wave RAM" end
    if not is_byte(offset) or offset > 15 then return nil, "wave RAM offset must be one of sixteen bytes" end
    if not is_byte(value) then return nil, "wave RAM byte must be an unsigned byte" end
    self.wave_ram[offset * 2], self.wave_ram[offset * 2 + 1] = floor(value / 16), value % 16
    return { ok = true }
end

-- The clocks from one step of the duty, the wave or the noise register to the next.
function Channel:period()
    if self.kind == "square" then return (FREQUENCIES - self.frequency) * 4 end
    if self.kind == "wave" then return (FREQUENCIES - self.frequency) * 2 end
    return self.divisor * 2 ^ self.noise_shift
end

-- The frequency the sweep goes to next; one past the top silences the channel.
function Channel:swept()
    local by = floor(self.sweep_shadow / 2 ^ self.sweep_shift)
    local to = self.sweep_shadow + (self.sweep_falling and -by or by)
    if to >= FREQUENCIES then self.enabled = false end
    return to
end

function Channel:trigger()
    self.enabled = self.dac
    if self.length == 0 then self.length = self.full_length end
    self.timer = self:period()
    self.volume, self.envelope_timer = self.envelope_initial, self.envelope_period
    if self.kind == "wave" then self.position = 0
    elseif self.kind == "noise" then self.lfsr = 0
    else
        self.sweep_shadow, self.sweep_timer = self.frequency, self.sweep_period > 0 and self.sweep_period or 8
        self.sweep_on = self.sweep_period > 0 or self.sweep_shift > 0
        if self.sweep_shift > 0 then self:swept() end
    end
end

function Channel:length_tick()
    if not self.length_enabled or self.length == 0 then return end
    self.length = self.length - 1
    if self.length == 0 then self.enabled = false end
end

function Channel:sweep_tick()
    self.sweep_timer = self.sweep_timer - 1
    if self.sweep_timer > 0 then return end
    self.sweep_timer = self.sweep_period > 0 and self.sweep_period or 8
    if not self.sweep_on or self.sweep_period == 0 or not self.enabled then return end
    local to = self:swept()
    if self.enabled and self.sweep_shift > 0 then
        self.frequency, self.sweep_shadow = to, to
        self:swept()
    end
end

function Channel:envelope_tick()
    if self.envelope_period == 0 then return end
    self.envelope_timer = self.envelope_timer - 1
    if self.envelope_timer > 0 then return end
    self.envelope_timer = self.envelope_period
    self.volume = math.max(0, min(DmgSynth.MAX_VOLUME, self.volume + (self.envelope_rising and 1 or -1)))
end

-- The two lowest bits, alike or not, are fed back at the top, and in the narrow form at bit 6 too.
local function next_noise(lfsr, narrow)
    local alike = lfsr % 2 == floor(lfsr / 2) % 2
    local shifted = floor(lfsr / 2) % 0x4000
    if narrow then shifted = shifted - floor(shifted / 0x40) % 2 * 0x40 + (alike and 0x40 or 0) end
    return shifted + (alike and 0x4000 or 0)
end

-- What the channel puts out at this moment, 0 to 15.
function Channel:output()
    if not self.enabled then return 0 end
    if self.kind == "square" then return DmgSynth.DUTY_PATTERNS[self.duty][self.position + 1] * self.volume end
    if self.kind == "wave" then return floor((self.wave_ram[self.position] or 0) * self.level) end
    return self.lfsr % 2 * self.volume
end

-- Runs for some clocks and answers what it put out over them: outputs times clocks.
function Channel:run(clocks)
    if not self.enabled then return 0 end
    local sum = 0
    while clocks > 0 do
        local step = min(self.timer, clocks)
        sum = sum + self:output() * step
        self.timer, clocks = self.timer - step, clocks - step
        if self.timer <= 0 then
            self.timer = self:period()
            if self.kind == "noise" then self.lfsr = next_noise(self.lfsr, self.narrow)
            else self.position = (self.position + 1) % (self.kind == "wave" and 32 or 8) end
        end
    end
    return sum
end

function DmgSynth.new()
    local synth = { square = Channel.new("square"), square2 = Channel.new("square"), wave = Channel.new("wave"), noise = Channel.new("noise"),
        sequencer_clocks = 0, sequencer_step = 0, sample_clocks = 0, sample_sum = 0, charge = 0, samples = {}, quiet = true }
    synth.channels, synth.shares = { synth.square, synth.square2, synth.wave, synth.noise }, { 1, 1, 1, 1 }
    return setmetatable(synth, DmgSynth)
end

local function write_all(channel, registers)
    for index = 1, #registers do
        local written, problem = channel:write_register(index, registers[index])
        if not written then return nil, problem end
    end
    return { ok = true }
end

-- Channel 1's NR10 to NR14.
function DmgSynth:write_square(registers) return write_all(self.square, registers) end

-- Channel 4's NR42 and NR43, and the NR44 that 0f:49ff writes after them.
function DmgSynth:write_noise(registers, trigger)
    local written, problem = write_all(self.noise, registers)
    if written and trigger then written, problem = self.noise:write_register(3, trigger) end
    return written, problem
end

-- NR51: which channels go to the right (bits 0-3) and the left (bits 4-7). We play one channel of sound, as the console's own
-- speaker does, so a channel on one side only is heard at half.
function DmgSynth:write_pan(value)
    for index = 1, 4 do self.shares[index] = (bits(value, index - 1, 1) + bits(value, index + 3, 1)) / 2 end
end

-- Whether the last frame was silent throughout: a sound that has ended still rings down for a few frames.
function DmgSynth:is_quiet() return self.quiet end

function DmgSynth:sequencer_tick()
    self.sequencer_step = (self.sequencer_step + 1) % 8
    local step = self.sequencer_step
    if step % 2 == 0 then for _, channel in ipairs(self.channels) do channel:length_tick() end end
    if step == 2 or step == 6 then self.square:sweep_tick() end
    if step == 7 then
        self.square:envelope_tick()
        self.square2:envelope_tick()
        self.noise:envelope_tick()
    end
end

function DmgSynth:advance_frame()
    local remaining, shares = DmgSynth.FRAME_CLOCKS, self.shares
    self.quiet = true
    while remaining > 0 do
        local step = min(DmgSynth.CYCLES_PER_SAMPLE - self.sample_clocks, DmgSynth.CLOCKS_PER_SEQUENCER_STEP - self.sequencer_clocks, remaining)
        for index = 1, 4 do self.sample_sum = self.sample_sum + self.channels[index]:run(step) * shares[index] end
        self.sample_clocks, self.sequencer_clocks, remaining = self.sample_clocks + step, self.sequencer_clocks + step, remaining - step
        if self.sequencer_clocks >= DmgSynth.CLOCKS_PER_SEQUENCER_STEP then
            self.sequencer_clocks = 0
            self:sequencer_tick()
        end
        if self.sample_clocks >= DmgSynth.CYCLES_PER_SAMPLE then
            local level = self.sample_sum / DmgSynth.CYCLES_PER_SAMPLE
            local heard = level - self.charge
            self.charge = level - heard * KEPT
            local sample = math.max(-DmgSynth.MAX_SAMPLE, min(DmgSynth.MAX_SAMPLE, floor(heard * DmgSynth.MIX_GAIN + 0.5)))
            if sample ~= 0 then self.quiet = false end
            self.samples[#self.samples + 1] = sample
            self.sample_clocks, self.sample_sum = 0, 0
        end
    end
end

-- The samples rendered so far, which are the caller's from now on.
function DmgSynth:take_samples()
    local samples = self.samples
    self.samples = {}
    return samples
end

return DmgSynth
