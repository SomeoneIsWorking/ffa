-- The snowfield: the wind's ripples on FFA's blank snow ($25), and its leafless shrub ($35), forked twigs standing
-- out of the snow.
local StageModels = require("love.render.stage_models")

local StageSnow = {}

local SHRUB, SNOW = 0x35, 0x25
-- Its picture has no other colour than white, so its shades come from the shrub's.
local SHADE = 0x23
StageSnow.GROUND = SNOW
local painted, chance = StageModels.painted, StageModels.chance

-- One twig as a dark blade with a lighter side, from its root to its tip.
local function twig(builder, light, from, to, thick, vertices)
    painted(builder, SHRUB, 3, light, { { from[1] - thick, from[2], from[3] }, { from[1] + thick, from[2], from[3] },
        { to[1] + thick * 0.3, to[2], to[3], 0.1 }, { to[1] - thick * 0.3, to[2], to[3], 0.1 } }, vertices)
    painted(builder, SHRUB, 2, light, { { from[1] - thick, from[2], from[3] + 0.01 }, { from[1], from[2], from[3] + 0.01 },
        { to[1], to[2], to[3] + 0.01, 0.1 }, { to[1] - thick * 0.3, to[2], to[3] + 0.01, 0.1 } }, vertices)
end

function StageSnow.thorn(builder, plant, vertices)
    local x, z, ground = plant.x + 0.5, plant.z + 0.62, plant.y
    local light = builder:light(x, ground + 0.6, z + 0.25)
    -- The snow blown against its root, where it grows in snow.
    if builder.stage:area_at(plant.x, plant.z).top == SNOW then
        local drift = {}
        for step = 0, 9 do
            local angle = step * math.pi / 5
            drift[#drift + 1] = { x + math.cos(angle) * 0.42, ground + 0.03 + 0.07 * (step % 5 == 0 and 0 or 1), z + math.sin(angle) * 0.22 }
        end
        painted(builder, SNOW, 0, light, drift, vertices)
    end
    local branches = 7
    for branch = 0, branches - 1 do
        local spread = (branch / (branches - 1) - 0.5) * 2
        local lean = spread + 0.25 * (chance(plant.x + branch, plant.z, 51) - 0.5)
        local high = 1.15 - 0.4 * math.abs(spread) + 0.25 * chance(plant.x, plant.z + branch, 52)
        local out = 0.16 * (chance(plant.x + branch, plant.z, 53) - 0.3)
        local fork = { x + lean * 0.24, ground + high * 0.5, z + out * 0.5 }
        twig(builder, light, { x + lean * 0.06, ground + 0.04, z }, fork, 0.055, vertices)
        twig(builder, light, fork, { x + lean * 0.52, ground + high, z + out }, 0.04, vertices)
        twig(builder, light, fork, { x + lean * 0.18 + 0.1 * (branch % 2 == 0 and 1 or -1), ground + high * 0.95, z + out }, 0.032, vertices)
    end
end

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
