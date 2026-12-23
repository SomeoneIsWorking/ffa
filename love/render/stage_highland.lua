-- What the western mountains have of their own: the plank bridge across the great fall, mountain thistles, beds of
-- flowers, and ivy in rock nobody climbs. Shapes are designed here as in love/render/stage_models.lua.
local StageModels = require("love.render.stage_models")

local StageHighland = {}

local PICTURES = StageModels.PICTURES
local chance, painted, polygon, scaled = StageModels.chance, StageModels.painted, StageModels.polygon, StageModels.scaled
-- FFA's bridge from west to east, and its bed of flowers.
local DECK, FLOWERS = 0x29, 0x4A

StageHighland.ivy = require("love.render.stage_vine").vine

-- FFA's bridge in pixels: its three uneven slats, first and last column, between which darker ones lie deeper; they run from cord to cord.
local SLATS, SPLIT = { { 1, 4 }, { 6, 10 }, { 12, 15 } }, 1 / 16
local RAISED, DEEP = 0.07, 0.2

local function plate(builder, number, light, x0, y0, x1, y1, z)
    painted(builder, PICTURES.wall, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

-- A foot-bridge of slats tied side by side on two cords, as FFA draws it: no rail, FFA's own picture on it, each slat standing up a little.
function StageHighland.span(builder, span)
    if span.rope then return require("love.render.stage_sky").rope_bridge(builder, span) end
    local north, south = span.z, span.z + 1
    for x = span.x, span.x1 do
        local light = builder:light(x + 0.5, span.y + 0.1, span.z + 0.6)
        polygon(builder, DECK, scaled(light, 0.82), { { x, span.y, south, 0, 1 }, { x + 1, span.y, south, 1, 1 }, { x + 1, span.y, north, 1, 0 }, { x, span.y, north, 0, 0 } })
        for index, slat in ipairs(SLATS) do
            -- Worn wood: one lies a little higher than the next, or is a little paler.
            local a, b = slat[1] * SPLIT, (slat[2] + 1) * SPLIT
            local y = span.y + RAISED * (0.7 + 0.6 * chance(x * 3 + index, span.z, 51))
            local lit = scaled(light, 0.92 + 0.14 * chance(x * 3 + index, span.z, 52))
            polygon(builder, DECK, lit, { { x + a, y, south - SPLIT, a, 1 - SPLIT }, { x + b, y, south - SPLIT, b, 1 - SPLIT }, { x + b, y, north + SPLIT, b, SPLIT }, { x + a, y, north + SPLIT, a, SPLIT } })
            plate(builder, 3, light, x + a, span.y - DEEP * 0.6, x + b, y, south - SPLIT + 0.004)
            plate(builder, 1, scaled(light, 0.85), x + a + SPLIT, span.y - DEEP * 0.6 + SPLIT, x + b - SPLIT, y, south - SPLIT + 0.008)
        end
        -- The cord along the near side, and the dark under the bridge.
        plate(builder, 3, light, x, span.y - DEEP, x + 1, span.y, south - SPLIT)
        plate(builder, 2, light, x, span.y - DEEP + SPLIT * 0.5, x + 1, span.y - DEEP + SPLIT * 1.5, south - SPLIT + 0.01)
    end
end

-- FFA's $48: a mountain thistle, a sheaf of narrow toothed blades leaning with the wind over a low rosette.
local BLADES = { { 9, 0.5, 0.26, 0.09, 0 }, { 6, 0.36, 0.7, 0.075, 0.5 }, { 3, 0.2, 1.05, 0.06, 1.1 } }
local BLADE_SWAY = 0.3

function StageHighland.thistle(builder, plant, vertices)
    local size, ground = 0.88 + 0.26 * chance(plant.x, plant.z, 53), plant.y
    local x, z = plant.x + 0.5, plant.z + 0.6
    local light, turn = builder:light(x, ground + 0.6, z + 0.2), chance(plant.x, plant.z, 54) * math.pi
    for _, ring in ipairs(BLADES) do
        for blade = 0, ring[1] - 1 do
            local angle = turn + ring[5] + blade * 2 * math.pi / ring[1]
            local out_x, out_z = math.cos(angle), math.sin(angle)
            local reach, height = ring[2] * size, ring[3] * size
            local function at(along, up, across, sway)
                return { x + out_x * along * reach - out_z * across * size + 0.12 * up * height, ground + up * height,
                    z + out_z * along * reach + out_x * across * size, sway }
            end
            for side = -1, 1, 2 do
                local number = (side * -out_z < 0 or out_z > 0.7) and 1 or 2
                local wide = ring[4] * side
                painted(builder, PICTURES.thistle, number, light, { at(0.05, 0, 0, 0), at(0.4, 0.66, wide * 1.2, BLADE_SWAY * 0.2),
                    at(1, 0.96, 0, BLADE_SWAY), at(0.42, 0.72, 0, BLADE_SWAY * 0.2) }, vertices)
                -- A dark tooth on the blade's edge.
                painted(builder, PICTURES.tree, 3, light, { at(0.45, 0.68, wide * 1.1, BLADE_SWAY * 0.2), at(0.52, 0.74, wide * 2.1, BLADE_SWAY * 0.3),
                    at(0.62, 0.8, wide * 0.8, BLADE_SWAY * 0.4) }, vertices)
            end
        end
    end
end

-- Flowers on short stems, thick enough to be a bed and low enough to wade through.
local BLOOMS, PETALS = 9, 5

function StageHighland.flowers(builder, bed)
    local light = builder:light(bed.x + 0.5, bed.y + 0.2, bed.z + 0.6)
    for bloom = 0, BLOOMS - 1 do
        local function random(salt) return chance(bed.x + bloom * 1.7, bed.z, salt) end
        local x, z = bed.x + (bloom % 3 + 0.2 + 0.6 * random(55)) / 3, bed.z + (math.floor(bloom / 3) + 0.2 + 0.6 * random(56)) / 3
        local height, radius = 0.16 + 0.14 * random(57), 0.095 + 0.03 * random(58)
        local y = bed.y + height
        painted(builder, PICTURES.tree, 2, light, { { x - 0.02, bed.y, z }, { x + 0.02, bed.y, z }, { x + 0.015, y, z }, { x - 0.015, y, z } })
        for leaf = -1, 1, 2 do
            painted(builder, PICTURES.tree, leaf < 0 and 1 or 2, light, { { x, bed.y + 0.01, z + 0.01 }, { x + leaf * 0.13, bed.y + 0.1, z + 0.05 },
                { x + leaf * 0.04, bed.y + 0.1, z - 0.02 } })
        end
        local pale = random(59) > 0.62
        for petal = 0, PETALS - 1 do
            local a, b = random(60) + petal * 2 * math.pi / PETALS, random(60) + (petal + 0.86) * 2 * math.pi / PETALS
            painted(builder, FLOWERS, pale and 0 or 1, light, { { x, y, z }, { x + math.cos(a) * radius, y + 0.035, z + math.sin(a) * radius },
                { x + math.cos((a + b) / 2) * radius * 1.25, y + 0.03, z + math.sin((a + b) / 2) * radius * 1.25 },
                { x + math.cos(b) * radius, y + 0.035, z + math.sin(b) * radius } })
        end
        painted(builder, FLOWERS, pale and 1 or 2, light, { { x - 0.03, y + 0.045, z + 0.03 }, { x + 0.03, y + 0.045, z + 0.03 }, { x + 0.03, y + 0.045, z - 0.03 },
            { x - 0.03, y + 0.045, z - 0.03 } })
    end
end

return StageHighland
