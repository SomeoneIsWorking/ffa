-- Snow on things in a hand-designed stage: the lip over a snowy ledge, FFA's low shrubs under snow ($3d, $3e) and
-- snowy conifers. The snow's own ground and its leafless shrub are love/render/stage_snow.lua.
local StageModels = require("love.render.stage_models")

local StageFrost = {}

local SHRUB = 0x35
-- FFA's shrub under snow, whose picture holds the snow's white and its shade.
local COVERED = 0x3D
local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

-- Snow lying over a ledge's edge from (x0, z0) to (x1, z1): a rounded lip that hangs lower here and there, and icicles.
function StageFrost.lip(builder, x0, z0, x1, z1, level, light, part)
    local id, parts = COVERED, math.ceil(6 * (part or 1))
    local function hang(at)
        local x, z = x0 + (x1 - x0) * at / parts, z0 + (z1 - z0) * at / parts
        -- Ends meet the next cell's, so the depth depends on the place alone.
        return x, z, 0.24 + 0.2 * chance(math.floor(x * 12 + 0.5), math.floor(z * 12 + 0.5), 41)
    end
    for part = 0, parts - 1 do
        local ax, az, a = hang(part)
        local bx, bz, b = hang(part + 1)
        painted(builder, id, 0, scaled(light, 1.6), { { ax, level + 0.02, az - 0.02 }, { bx, level + 0.02, bz - 0.02 }, { bx, level - 0.08, bz + 0.17 },
            { ax, level - 0.08, az + 0.17 } })
        painted(builder, id, 0, scaled(light, 1.15), { { ax, level - 0.08, az + 0.17 }, { bx, level - 0.08, bz + 0.17 },
            { bx, level - b * 0.75, bz + 0.18 }, { ax, level - a * 0.75, az + 0.18 } })
        painted(builder, id, 1, scaled(light, 1.1), { { ax, level - a * 0.75, az + 0.18 }, { bx, level - b * 0.75, bz + 0.18 },
            { bx, level - b, bz + 0.13 }, { ax, level - a, az + 0.13 } })
        if chance(ax * 7 + part, az + level, 42) > 0.55 then
            local x, z, long = (ax + bx) / 2, (az + bz) / 2 + 0.15, 0.25 + 0.4 * chance(ax, az + part, 43)
            painted(builder, id, 1, scaled(light, 1.2), { { x - 0.04, level - 0.2, z }, { x + 0.04, level - 0.2, z }, { x, level - 0.2 - long, z } })
        end
    end
end

-- A little heap of snow, a flat dome.
local function heap(builder, light, x, y, z, wide, high, vertices)
    local sides, rings = 8, { { 1, 0 }, { 0.86, 0.5 }, { 0.5, 0.88 }, { 0, 1 } }
    local function at(ring, step)
        local angle = step * 2 * math.pi / sides + 0.2
        return { x + math.cos(angle) * wide * rings[ring][1], y + high * rings[ring][2], z + math.sin(angle) * wide * 0.72 * rings[ring][1] }
    end
    for ring = 1, #rings - 1 do
        for step = 0, sides - 1 do
            local shady = ring == 1 and math.cos((step + 0.5) * 2 * math.pi / sides + 0.2) > -0.3
            painted(builder, COVERED, shady and 1 or 0, scaled(light, 1.15), { at(ring, step), at(ring, step + 1), at(ring + 1, step + 1), at(ring + 1, step) },
                vertices)
        end
    end
end

-- A low shrub under a cap of snow, FFA's two pictures of it: its dry stalks show on one side of the foot.
local function covered(side)
    return function(builder, plant, vertices)
        local size = 0.92 + 0.18 * chance(plant.x, plant.z, 54)
        local x, y, z = plant.x + 0.5, plant.y, plant.z + 0.55
        local light = builder:light(x, y + 0.7, plant.z + 0.9)
        for stalk = 0, 8 do
            local at = x + side * (stalk / 8 - 0.28) * 0.52 * size
            local lean, high = (stalk % 3 - 1) * 0.06 + side * 0.03, (0.2 + 0.22 * chance(plant.x + stalk, plant.z, 55)) * size
            painted(builder, SHRUB, stalk % 3 == 1 and 3 or 2, light, { { at - 0.035, y, z + 0.32 }, { at + 0.035, y, z + 0.32 },
                { at + lean, y + high, z + 0.33, 0.1 } }, vertices)
        end
        heap(builder, light, x, y + 0.08, z, 0.44 * size, 0.52 * size, vertices)
        heap(builder, light, x - side * 0.2, y - 0.02, z + 0.16, 0.26 * size, 0.2 * size, vertices)
    end
end
StageFrost.drift, StageFrost.mound = covered(-1), covered(1)

-- An invented conifer of the snowfield: the wood's own tree, snow lying on every bough.
function StageFrost.snowpine(builder, plant, vertices)
    local size = 0.95 + 0.2 * chance(plant.x, plant.z, 56)
    local tree = setmetatable({ size = size }, { __index = plant })
    StageModels.tree(builder, tree, vertices)
    local x, z = plant.x + 0.5 + (chance(plant.x, plant.z, 2) - 0.5) * 0.12, plant.z + 0.6
    local light = builder:light(plant.x + 0.5, plant.y + 1, plant.z + 0.9)
    for tier, bough in ipairs({ { 0.40, 0.44, 0.90 }, { 0.74, 0.36, 1.26 }, { 1.08, 0.27, 1.62 }, { 1.40, 0.19, 2.0 } }) do
        local hem, radius, tip = plant.y + bough[1] * size, bough[2] * size, plant.y + bough[3] * size
        local function rim(step)
            local angle, out = tier + step * math.pi / 5, step % 2 == 0 and 1 or 0.55
            return { x + math.cos(angle) * radius * out, hem + (1 - out) * 0.3, z + math.sin(angle) * radius * out, 0.2 * bough[1] }
        end
        for step = 0, 9 do
            painted(builder, COVERED, math.cos(tier + (step + 0.5) * math.pi / 5) > 0.35 and 1 or 0, scaled(light, 1.15),
                { rim(step), rim(step + 1), { x, tip, z, 0.2 * bough[3] } }, vertices)
        end
    end
end

return StageFrost
