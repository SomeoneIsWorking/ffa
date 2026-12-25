-- The sound chip against the DMG's rules, each number worked out here by hand and none read from the synth. Whether whole songs
-- and effects sound like the original's is tools/check_sound.py's to say; the first synth passed its own tests and was wrong in
-- nearly all of what follows (issue 0254).
local DmgSynth = require("love.game.dmg_synth")

local Selftest = {}

local function same(got, wanted, what) assert(got == wanted, string.format("%s: %s, not %s", what, tostring(got), tostring(wanted))) end

local function render(synth, frames)
    local samples = {}
    for _ = 1, frames do
        synth:advance_frame()
        for _, value in ipairs(synth:take_samples()) do samples[#samples + 1] = value end
    end
    return samples
end

-- Hertz, from the times the sound crosses zero upwards.
local function pitch(samples)
    local first, last, count
    for index = 2, #samples do
        if samples[index - 1] < 0 and samples[index] >= 0 then
            local at = index - samples[index] / (samples[index] - samples[index - 1])
            first, last, count = first or at, at, (count or -1) + 1
        end
    end
    return count and count > 0 and count / (last - first) * DmgSynth.SAMPLE_RATE or 0
end

local function assert_pitches()
    -- Middle C on a square and an octave below it on the wave: FFA's $8706, whose low byte alone must change the pitch.
    for _, case in ipairs({ { 0x06, 0x87, 524.3 }, { 0x72, 0x86, 330.5 }, { 0x63, 0x85, 197.4 } }) do
        local low, high, hertz = unpack(case)
        for _, name in ipairs({ "square", "square2" }) do
            local synth = DmgSynth.new()
            assert(synth:write_square({ 0, 0, 0, 0xFF, 0x07 })) -- a rest: the low byte must be replaced, not added to
            for index, value in ipairs({ 0x00, 0x80, 0xF0, low, high }) do assert(synth[name]:write_register(index, value)) end
            local heard = pitch(render(synth, 30))
            assert(math.abs(heard - hertz) < hertz * 0.01, string.format("%s sounds %.1f Hz, not %.1f", name, heard, hertz))
        end
        local synth = DmgSynth.new()
        for offset = 0, 15 do assert(synth.wave:write_wave_ram(offset, offset < 8 and 0xFF or 0x00)) end
        for index, value in ipairs({ 0x80, 0x00, 0x20, low, high }) do assert(synth.wave:write_register(index, value)) end
        local heard = pitch(render(synth, 30))
        assert(math.abs(heard - hertz / 2) < hertz * 0.01, string.format("the wave sounds %.1f Hz, not %.1f", heard, hertz / 2))
    end
    -- A new low byte without a trigger is a bend: vibrato.
    local synth = DmgSynth.new()
    assert(synth:write_square({ 0x00, 0x80, 0xF0, 0x06, 0x87 }))
    assert(synth.square:write_register(4, 0x0A))
    same(synth.square.frequency, 0x70A, "a bent note's frequency")
end

local function assert_duties()
    for duty, share in ipairs({ 1 / 8, 2 / 8, 4 / 8, 6 / 8 }) do
        local synth = DmgSynth.new()
        assert(synth:write_square({ 0x00, (duty - 1) * 0x40, 0xF0, 0x00, 0x84 }))
        local sum = synth.square:run(1024 * 4 * 8)
        same(sum / (1024 * 4 * 8 * 15), share, "the share of the time duty " .. duty - 1 .. " is high")
    end
end

local function volumes(channel, ticks)
    local seen = { channel.volume }
    for _ = 1, ticks do channel:envelope_tick(); seen[#seen + 1] = channel.volume end
    return table.concat(seen, " ")
end

local function assert_envelopes()
    local function square(nr12)
        local synth = DmgSynth.new()
        assert(synth:write_square({ 0x00, 0x80, nr12, 0x00, 0x84 }))
        return synth.square
    end
    same(volumes(square(0x33), 12), "3 3 3 2 2 2 1 1 1 0 0 0 0", "volume 3 falling every third tick")
    same(volumes(square(0xD9), 4), "13 14 15 15 15", "volume 13 rising")
    same(volumes(square(0x50), 4), "5 5 5 5 5", "volume 5 with no envelope")
    -- Every channel that has one runs its own, 64 times a second: from 8 at a step per 1/64 s it is silent after an eighth.
    for _, name in ipairs({ "square", "square2", "noise" }) do
        local synth = DmgSynth.new()
        local first = name == "noise" and 0 or 2
        if name ~= "noise" then assert(synth[name]:write_register(4, 0x00)) end
        assert(synth[name]:write_register(first + 1, 0x81))
        assert(synth[name]:write_register(name == "noise" and 3 or 5, 0x80))
        render(synth, 4)
        assert(synth[name].volume >= 3 and synth[name].volume <= 5, name .. "'s envelope is at " .. synth[name].volume .. " half way")
        render(synth, 5)
        same(synth[name].volume, 0, name .. "'s volume after its envelope")
    end
end

local function assert_lengths()
    for name, case in pairs({ square2 = { 2, 0x80 + 64 - 32 }, wave = { 2, 256 - 32 } }) do -- 32 ticks of 256 Hz: an eighth of a second
        local synth = DmgSynth.new()
        if name == "wave" then assert(synth.wave:write_register(1, 0x80)) else assert(synth.square2:write_register(3, 0xF0)) end
        assert(synth[name]:write_register(case[1], case[2]))
        assert(synth[name]:write_register(5, 0xC4))
        render(synth, 6)
        assert(synth[name].enabled, name .. " ended before its length")
        render(synth, 3)
        assert(not synth[name].enabled, name .. " sounds on past its length")
    end
end

local function assert_sweep()
    local function swept(nr10, frequency, ticks)
        local synth = DmgSynth.new()
        assert(synth:write_square({ nr10, 0x80, 0xF0, frequency % 0x100, 0x80 + math.floor(frequency / 0x100) }))
        for _ = 1, ticks do synth.square:sweep_tick() end
        return synth.square.enabled and synth.square.frequency or "silent"
    end
    -- NR10 is period (bits 4-6), direction (bit 3) and shift (bits 0-2). The trigger itself moves nothing.
    same(swept(0x11, 1000, 0), 1000, "a sweep before its first tick")
    same(swept(0x11, 800, 1), 1200, "up by a half")
    same(swept(0x1A, 1000, 1), 750, "down by a quarter")
    same(swept(0x32, 1000, 2), 1000, "a period of 3 after two ticks")
    same(swept(0x32, 1000, 3), 1250, "a period of 3 after three ticks")
    same(swept(0x02, 1000, 9), 1000, "a period of 0")
    same(swept(0x10, 1000, 1), 1000, "a shift of 0")
    same(swept(0x11, 1500, 0), "silent", "a sweep that would pass the top")
end

local function assert_noise()
    -- The clocks of one step: NR43's low three bits choose 8, 16, 32 ... 112, doubled once for each of its high four bits.
    for value, clocks in pairs({ [0x00] = 8, [0x01] = 16, [0x07] = 112, [0x20] = 32, [0x34] = 512, [0x80] = 2048 }) do
        local synth = DmgSynth.new()
        assert(synth:write_noise({ 0xF0, value }, 0x80))
        synth.noise:run(clocks - 1)
        same(synth.noise.lfsr, 0, string.format("NR43 $%02x a clock early", value))
        synth.noise:run(1)
        same(synth.noise.lfsr, 0x4000, string.format("NR43 $%02x on its clock", value))
    end
    for nr43, wanted in pairs({ [0x00] = 32767, [0x08] = 127 }) do
        local synth = DmgSynth.new()
        assert(synth:write_noise({ 0xF0, nr43 }, 0x80))
        synth.noise:run(8 * 40)
        local start, steps = synth.noise.lfsr, 0
        repeat synth.noise:run(8); steps = steps + 1 until synth.noise.lfsr == start or steps > 40000
        same(steps, wanted, "steps before the noise repeats")
    end
end

local function assert_output()
    local synth = DmgSynth.new()
    assert(synth:write_square({ 0x00, 0x80, 0xF0, 0x00, 0x84 }))
    local least, most = 0, 0
    for _, value in ipairs(render(synth, 20)) do
        same(value, math.floor(value), "a sample")
        least, most = math.min(least, value), math.max(most, value)
    end
    assert(least < -3000 and most > 3000 and most <= DmgSynth.MAX_SAMPLE, "a tone does not swing about nothing: " .. least .. " to " .. most)
    assert(not synth:is_quiet(), "a sounding chip says it is quiet")
    synth:write_pan(0xEE)
    render(synth, 20)
    assert(synth:is_quiet(), "channel 1 is heard with both its sides off")
    synth:write_pan(0xFF)
    assert(synth.square:write_register(3, 0x00))
    render(synth, 20)
    assert(synth:is_quiet() and not synth.square.enabled, "a channel whose converter is off is heard")
    assert(not synth.square:write_register(6, 0) and not synth.square:write_register(1, 256) and not synth.square:write_wave_ram(0, 0))
end

function Selftest.run()
    assert_pitches()
    assert_duties()
    assert_envelopes()
    assert_lengths()
    assert_sweep()
    assert_noise()
    assert_output()
    return true
end

return Selftest
