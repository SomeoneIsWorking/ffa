-- The snowfield: the wind's ripples on FFA's blank snow ($25).
local StageModels = require("love.render.stage_models")

local StageSnow = {}

local SNOW = 0x25
-- Its picture has no other colour than white, so its shades come from the shrub's.
local SHADE = 0x23
StageSnow.GROUND = SNOW
local painted, chance = StageModels.painted, StageModels.chance

-- A ripple here and there: a crescent of blue shade under a bright crest.
function StageSnow.ground(builder, x, z, level)
    if chance(x, z, 61) < 0.45 then return end
    local wide, turn = 0.28 + 0.3 * chance(x, z, 62), 0.06 * (chance(x, z, 63) - 0.5)
    local middle, at_z = x + 0.32 + 0.36 * chance(x, z, 64), z + 0.2 + 0.6 * chance(x, z, 65)
    local light = builder:light(middle, level, at_z)
    for step = 0, 5 do
        local a, b = step / 3 - 1, (step + 1) / 3 - 1
        local function at(along, down) return { middle + along * wide, level + 0.006, at_z + turn * along * 4 - 0.12 * (1 - along * along) + down * (1 - along * along) } end
        painted(builder, SHADE, 1, light, { at(a, 0), at(b, 0), at(b, 0.075), at(a, 0.075) })
    end
end

return StageSnow
