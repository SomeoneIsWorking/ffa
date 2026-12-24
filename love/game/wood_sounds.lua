-- The sounds of an axe in a tree. FFA has none, so these are our own, made the way its machine would: a square wave and shifted
-- noise, sixteen steps of loudness.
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

-- The blade bites: a click, then the hollow knock of the trunk.
function WoodSounds.chop()
    local bite, knock = noise(true), square()
    return sound(0.17, function(at)
        return bite(9000 - 40000 * at) * 0.42 * step(1 - at / 0.045)
            + knock(150 + 190 * math.exp(-at * 45)) * 0.36 * step(math.max(0, 1 - at / 0.16) ^ 1.6)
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

return WoodSounds
