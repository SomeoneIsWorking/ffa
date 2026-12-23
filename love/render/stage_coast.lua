-- The boulders strewn over the north-western shore ($3b): FFA's round rock, which a heavy weapon breaks.
local StageModels = require("love.render.stage_models")

local StageCoast = {}

local PICTURES = StageModels.PICTURES
local chance, painted, polygon, scaled = StageModels.chance, StageModels.painted, StageModels.polygon, StageModels.scaled

-- The rock's girth from its foot to its crown: { reach, height }.
local GIRTH = { { 0.36, 0 }, { 0.45, 0.2 }, { 0.42, 0.46 }, { 0.29, 0.68 }, { 0.1, 0.78 } }
local SIDES = 9

function StageCoast.boulder(builder, plant, vertices)
    local size = 0.95 + 0.16 * chance(plant.x, plant.z, 61)
    local x, z, ground = plant.x + 0.5, plant.z + 0.55, plant.y
    local turn = 6 * chance(plant.x, plant.z, 62)
    local light = builder:light(x, ground + 0.8, plant.z + 0.98)
    local rock, sunny = PICTURES.rock, builder.atlas.light_slots[PICTURES.rock]
    local function at(ring, side)
        local angle = side * 2 * math.pi / SIDES + turn
        -- Weathered corners: every side reaches its own way out, the same from foot to crown.
        local reach = GIRTH[ring][1] * size * (0.88 + 0.24 * chance(plant.x + side % SIDES, plant.z, 63))
        return { x + math.cos(angle) * reach, ground + GIRTH[ring][2] * size, z + math.sin(angle) * reach * 0.9,
            0.5 + math.cos(angle) * reach, 0.95 - GIRTH[ring][2] + 0.3 * math.sin(angle) * reach }
    end
    local crown = {}
    for side = 0, SIDES - 1 do
        for ring = 1, #GIRTH - 1 do
            polygon(builder, ring >= 3 and sunny or rock, scaled(light, ring == 1 and 0.8 or 1.05),
                { at(ring, side), at(ring, side + 1), at(ring + 1, side + 1), at(ring + 1, side) }, vertices)
        end
        crown[side + 1] = at(#GIRTH, side)
    end
    polygon(builder, sunny, light, crown, vertices)
    -- Grass grown up round its foot.
    for blade = 0, 6 do
        local out = (blade / 6 - 0.5) * 0.78 * size
        local lean, high = (chance(plant.x + blade, plant.z, 64) - 0.5) * 0.12, 0.12 + 0.12 * chance(plant.x, plant.z + blade, 65)
        local front = z + 0.42 * size - 0.5 * out * out
        painted(builder, PICTURES.bush, blade % 2 + 1, light, { { x + out - 0.04, ground, front }, { x + out + 0.04, ground, front },
            { x + out + lean, ground + high, front + 0.02, 0.2 } }, vertices)
    end
end

return StageCoast
