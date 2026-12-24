-- The sounds of an axe in a tree and of a sickle in leaves. FFA has none, so these are our own, made the way its machine would: a square wave and shifted
-- noise, sixteen steps of loudness. Only the chop is no machine's: a square wave blips where wood should knock.
local WoodSounds = {}

WoodSounds.RATE = 22050

local function sound(seconds, voice)
    local samples = {}
    for index = 0, math.floor(seconds * WoodSounds.RATE) - 1 do
        samples[index + 1] = math.max(-1, math.min(1, voice(index / WoodSounds.RATE)))
    end
    return samples
end

-- The machine's noise: a register of 15 bits, or 7 for a harder tone, moved on `clock` times a second.
local function noise(short)
    local register, phase = 0x7FFF, 0
    return function(clock)
        phase = phase + clock / WoodSounds.RATE
        while phase >= 1 do
            phase = phase - 1
            local low, next_ = register % 2, math.floor(register / 2) % 2
            local bit = low ~= next_ and 1 or 0
            register = math.floor(register / 2) + bit * 0x4000
            if short then register = register - math.floor(register / 0x40) % 2 * 0x40 + bit * 0x40 end
        end
        return register % 2 == 0 and 1 or -1
    end
end

local function square()
    local phase = 0
    return function(pitch)
        phase = (phase + pitch / WoodSounds.RATE) % 1
        return phase < 0.5 and 1 or -1
    end
end

local function step(loudness) return math.floor(math.max(0, math.min(1, loudness)) * 15 + 0.5) / 15 end

-- What a struck trunk rings with: pitch, loudness, and how fast each dies. They are no chord, so it knocks and does not sing.
local TRUNK = { { 118, 0.50, 34 }, { 287, 0.42, 48 }, { 463, 0.34, 62 }, { 811, 0.20, 85 }, { 1290, 0.12, 120 } }

-- The blade bites with a crack, the trunk knocks, dull and short, and a few splinters tear.
function WoodSounds.chop()
    local crack, tear = noise(false), noise(false)
    local dull, last = 0, 0
    return sound(0.2, function(at)
        -- The crack loses its hiss: only its body is wood.
        dull = dull + (crack(11000) - dull) * 0.34
        local knock = 0
        for _, tone in ipairs(TRUNK) do knock = knock + tone[2] * math.exp(-at * tone[3]) * math.sin(2 * math.pi * tone[1] * at) end
        local splinter = 0
        for _, when in ipairs({ 0.034, 0.052, 0.081 }) do
            if at >= when then splinter = math.max(splinter, math.exp(-(at - when) * 260) * (1 - when * 7)) end
        end
        last = last + (tear(8000) - last) * 0.5
        return (dull * 0.95 * math.exp(-at * 95) + knock * 0.8 + last * 0.22 * splinter) * math.min(1, (0.2 - at) / 0.03)
    end)
end

-- The boughs rush down, the trunk hits the ground, and leaves settle.
function WoodSounds.crash()
    local boughs, thud, trunk = noise(false), noise(false), square()
    return sound(0.75, function(at)
        local after = at - 0.1
        local rush = after < 0 and 0.2 + 0.5 * at / 0.1 or 0.75 * math.exp(-after * 6)
        local hit = after < 0 and 0 or math.exp(-after * 16)
        return boughs(after < 0 and 7000 + 30000 * at or 9000 - 7000 * math.min(1, after)) * 0.3 * step(rush)
            + thud(900) * 0.28 * step(hit) + trunk(46 + 60 * hit) * 0.34 * step(hit)
    end)
end

-- The takes of a plant being cut are recorded (data/sounds/README.md): no made-up voice sounded like leaves.
WoodSounds.LEAVES = { "leaves-1", "leaves-2", "leaves-3" }

-- A recording's samples: a plain WAV of 16 bits, one channel, at RATE.
function WoodSounds.recorded(filesystem, name)
    local bytes = assert(filesystem:read("data/sounds/" .. name .. ".wav"))
    local function number(at, size)
        local value = 0
        for index = size - 1, 0, -1 do value = value * 0x100 + bytes:byte(at + index) end
        return value
    end
    assert(bytes:sub(1, 4) == "RIFF" and bytes:sub(9, 16) == "WAVEfmt " and number(23, 2) == 1 and number(25, 4) == WoodSounds.RATE
        and number(35, 2) == 16, name .. " is no plain recording")
    local at = 13
    while bytes:sub(at, at + 3) ~= "data" do at = at + 8 + number(at + 4, 4) end
    local samples = {}
    for index = 0, math.min(number(at + 4, 4), #bytes - at - 7) / 2 - 1 do
        local value = number(at + 8 + index * 2, 2)
        samples[index + 1] = (value < 0x8000 and value or value - 0x10000) / 0x8000
    end
    return samples
end

return WoodSounds
