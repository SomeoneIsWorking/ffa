-- A chasm: how daylight fails on its way down, and the poison vapour lying at its bottom.
local StageModels = require("love.render.stage_models")

local StageChasm = {}

-- Ground this low is a chasm's floor; light fades from the rim down over so many levels, to what is left.
local FLOOR, RIM, FADE, LEAST = -4, -1.3, 3, 0.08
-- A picture map $00 never shows, whose atlas slot carries the vapour's colours (`colour` line of the stage).
local VAPOUR = 0x0F
local DRIFT = 0.5

-- The part of the daylight that reaches height `y` over ground at `ground`.
function StageChasm.daylight(y, ground)
    if ground > FLOOR or ground == -math.huge then return 1 end
    return math.max(LEAST, math.min(1, 1 - (RIM - y) / FADE))
end

-- Over lava (`lava=1` on the stage line) the rock glows red from below, up to the ground at 0 that daylight reaches.
local GLOW, DEEP = { 1, 0.62, 0.42 }, 3.6
function StageChasm.lava_light(y)
    local down, light = math.max(0, math.min(1, -y / DEEP)), {}
    for channel = 1, 3 do light[channel] = 1 - (1 - GLOW[channel]) * down end
    return light
end

-- A soft random field from 0 to 1, its lumps `size` pixels wide.
local function lumps(column, row, size, salt)
    local x, z = column / size, row / size
    local x0, z0 = math.floor(x), math.floor(z)
    local function at(dx, dz) return StageModels.chance(x0 + dx, z0 + dz, salt) end
    local a, b = x - x0, z - z0
    return (at(0, 0) * (1 - a) + at(1, 0) * a) * (1 - b) + (at(0, 1) * (1 - a) + at(1, 1) * a) * b
end

-- One bank of vapour, lying flat: ragged pixels in FFA's own dither, dark at the hem and pale in its thick.
function StageChasm.vapour(builder, vapour)
    local full, reach = { 1, 1, 1 }, math.floor(vapour.size * 16)
    local left, near = math.floor(vapour.x * 16), math.floor(vapour.z * 16)
    for row = -reach, reach do
        for column = -reach, reach, 2 do
            local thin = math.sqrt((column / reach) ^ 2 + (row / reach * 1.7) ^ 2)
                + 0.9 * (lumps(left + column, (near + row) * 1.8, 7, 41) - 0.5) + ((column / 2 + row) % 2 - 0.5) * 0.22
            if thin < 0.86 then
                local x, z = (left + column) / 16, (near + row) / 16
                StageModels.painted(builder, VAPOUR, thin < 0.14 and 1 or thin < 0.48 and 2 or 3, full, { { x, vapour.y, z + 1 / 16, DRIFT },
                    { x + 2 / 16, vapour.y, z + 1 / 16, DRIFT }, { x + 2 / 16, vapour.y, z, DRIFT }, { x, vapour.y, z, DRIFT } })
            end
        end
    end
end

return StageChasm
