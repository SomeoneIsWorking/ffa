-- The dead ground of the great marsh: black mud with the stubble of drowned reeds, sunken branches and bleached stone,
-- and on the ledges round it the snags, trees the water killed long ago. Shapes are designed here; FFA's pictures give
-- their colours. An area's `growth=` names one of `StageMire.GROWTHS`.
local StageModels = require("love.render.stage_models")

local StageMire = {}

local PICTURES = StageModels.PICTURES
local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

local BARK, BLEACHED = 0x35, 0x49

-- A stick from one point to another: a dark blade, its sunny side bleached.
local function stick(builder, light, from, to, thick, vertices)
    local run_x, run_z = to[1] - from[1], to[3] - from[3]
    local long = math.max(0.001, math.sqrt(run_x * run_x + run_z * run_z))
    -- A standing stick is wide across the view; a lying one across its own length.
    local standing = math.abs(to[2] - from[2]) > long
    local across_x, across_z = standing and 1 or math.abs(run_z) / long, standing and 0 or -run_x / long * (run_z < 0 and -1 or 1)
    local function strip(id, number, side0, side1, tip, lift)
        local function at(point, side, narrow)
            return { point[1] + across_x * side * thick * narrow, point[2] + lift, point[3] + across_z * side * thick * narrow + lift }
        end
        painted(builder, id, number, light, { at(from, side0, 1), at(from, side1, 1), at(to, side1, tip), at(to, side0, tip) }, vertices)
    end
    strip(BARK, 3, -1, 1, 0.4, 0)
    strip(BLEACHED, 1, -0.95, 0.3, 0.4, 0.006)
end

-- A mud flat: a dark wet patch, broken reeds, now and then a branch half sunk in it.
local function dead(builder, x, z, level)
    local middle, at_z = x + 0.3 + 0.4 * chance(x, z, 201), z + 0.3 + 0.4 * chance(x, z, 202)
    local light = builder:light(middle, level, at_z)
    for flat = 0, 1 do
        -- Two shades of mud, the wetter one lying in the drier. Neighbours overlap, so each lies at a height of its own.
        local wide, long, patch = (0.62 + 0.2 * chance(x, z, 204)) * (1 - 0.5 * flat), (0.42 + 0.16 * chance(x, z, 205)) * (1 - 0.55 * flat), {}
        local lift = 0.004 + 0.012 * flat + 0.01 * chance(x, z, 203)
        for step = 0, 12 do
            local angle = -step * 2 * math.pi / 13
            local reach = 0.75 + 0.4 * chance(x + step, z + flat, 206)
            patch[step + 1] = { middle + math.cos(angle) * wide * reach, level + lift, at_z + math.sin(angle) * long * reach }
        end
        if flat == 0 or chance(x, z, 214) > 0.55 then painted(builder, PICTURES.wall, 2, scaled(light, flat == 0 and 0.8 or 0.6), patch) end
    end
    for reed = 0, 5 do
        local reed_x, reed_z = x + 0.08 + 0.84 * chance(x + reed, z, 207), z + 0.1 + 0.8 * chance(x, z + reed, 208)
        local high, lean = 0.08 + 0.14 * chance(x + reed, z, 209), 0.12 * (chance(x, z + reed, 210) - 0.5)
        painted(builder, BLEACHED, reed % 2 + 1, light, { { reed_x - 0.018, level, reed_z }, { reed_x + 0.018, level, reed_z },
            { reed_x + lean + 0.014, level + high, reed_z }, { reed_x + lean - 0.014, level + high, reed_z } })
    end
    if chance(x, z, 211) > 0.78 then
        local turn, long = (chance(x, z, 212) - 0.5) * 1.6, 0.35 + 0.2 * chance(x, z, 213)
        local out_x, out_z = math.cos(turn) * long, math.sin(turn) * long
        local fork = { middle + out_x * 0.2, level + 0.05, at_z + out_z * 0.2 }
        stick(builder, light, { middle - out_x, level + 0.02, at_z - out_z }, fork, 0.05)
        stick(builder, light, fork, { middle + out_x, level + 0.1, at_z + out_z }, 0.035)
        stick(builder, light, fork, { middle + out_x * 0.7, level + 0.22, at_z + out_z - 0.22 }, 0.03)
    end
end

StageMire.GROWTHS = { dead = dead }

-- A bare trunk, broken off at the top, with a few crooked limbs.
function StageMire.snag(builder, plant, vertices)
    local x, z, ground = plant.x + 0.5, plant.z + 0.6, plant.y
    local light = builder:light(x, ground + 0.8, z + 0.3)
    local high, lean = 1.5 + 0.5 * chance(plant.x, plant.z, 221), 0.3 * (chance(plant.x, plant.z, 222) - 0.5)
    local crook = { x - lean * 0.6, ground + high * 0.45, z }
    for root = -1, 1 do stick(builder, light, { x, ground + 0.16, z }, { x + root * 0.28, ground, z + 0.1 }, 0.07, vertices) end
    stick(builder, light, { x, ground, z }, crook, 0.13, vertices)
    stick(builder, light, crook, { x + lean, ground + high, z }, 0.09, vertices)
    for limb = 0, 3 do
        local side, up = limb % 2 == 0 and -1 or 1, 0.4 + 0.13 * limb
        local reach = (0.5 - 0.07 * limb) * (0.8 + 0.4 * chance(plant.x + limb, plant.z, 223))
        local from = { x - lean * 0.3, ground + high * up, z + 0.01 }
        local elbow = { from[1] + side * reach * 0.6, from[2] + 0.12, z + 0.02 }
        stick(builder, light, from, elbow, 0.05, vertices)
        stick(builder, light, elbow, { elbow[1] + side * reach * 0.4, elbow[2] + 0.32, z + 0.02 }, 0.035, vertices)
        stick(builder, light, elbow, { elbow[1] + side * reach * 0.5, elbow[2] + 0.02, z + 0.03 }, 0.025, vertices)
    end
end

return StageMire
