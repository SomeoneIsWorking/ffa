-- What the western mountains have of their own: the plank bridge across the great fall, mountain thistles, beds of
-- flowers, and ivy in rock nobody climbs. Shapes are designed here as in love/render/stage_models.lua.
local StageModels = require("love.render.stage_models")

local StageHighland = {}

local PICTURES = StageModels.PICTURES
local chance, painted, polygon, scaled = StageModels.chance, StageModels.painted, StageModels.polygon, StageModels.scaled
-- FFA's bridge from west to east, and its bed of flowers.
local DECK, FLOWERS = 0x29, 0x4A
local PIXEL = 1 / 16

StageHighland.ivy = require("love.render.stage_vine").vine

-- The bridge: planks laid across two long beams, a rail on posts each side, and struts down to the rock at both ends.
local PLANKS, THICK, BEAM = 4, 0.12, 0.22
local RAIL = { high = 0.62, post = 0.06, thick = 0.1 }
-- How far down the bank a strut stands, and how far along the bridge it reaches.
local STRUT = { down = 1.7, reach = 1.2, wide = 0.16 }

local function plate(builder, number, light, x0, y0, x1, y1, z)
    painted(builder, PICTURES.wall, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function rail(builder, span, z)
    local length = span.x1 + 1 - span.x
    for part = 0, length * 2 - 1 do
        local x0, x1 = span.x + part / 2, span.x + (part + 1) / 2
        local light = builder:light((x0 + x1) / 2, span.y + RAIL.high, z + 0.1)
        local y = span.y + RAIL.high
        plate(builder, 2, light, x0, y - RAIL.thick, x1, y, z)
        plate(builder, 3, light, x0, y - RAIL.thick - 0.03, x1, y - RAIL.thick, z)
        painted(builder, PICTURES.wall, 0, light, { { x0, y, z }, { x1, y, z }, { x1, y, z - 0.1 }, { x0, y, z - 0.1 } })
    end
    for post = 0, length do
        local x = span.x + post
        local light = builder:light(x, span.y + 0.4, z + 0.1)
        plate(builder, 3, light, x - RAIL.post - 0.03, span.y - 0.3, x + RAIL.post + 0.03, span.y + RAIL.high + 0.12, z + 0.01)
        plate(builder, 1, light, x - RAIL.post, span.y - 0.27, x + RAIL.post, span.y + RAIL.high + 0.1, z + 0.02)
        painted(builder, PICTURES.wall, 0, light, { { x - RAIL.post - 0.03, span.y + RAIL.high + 0.12, z + 0.02 },
            { x + RAIL.post + 0.03, span.y + RAIL.high + 0.12, z + 0.02 }, { x + RAIL.post + 0.03, span.y + RAIL.high + 0.12, z - 0.12 },
            { x - RAIL.post - 0.03, span.y + RAIL.high + 0.12, z - 0.12 } })
    end
end

function StageHighland.span(builder, span)
    if span.rope then return require("love.render.stage_sky").rope_bridge(builder, span) end
    local x0, x1, north, south = span.x, span.x1 + 1, span.z + 0.06, span.z + 0.96
    for plank = 0, (x1 - x0) * PLANKS - 1 do
        local a, b = x0 + plank / PLANKS, x0 + (plank + 1) / PLANKS - 0.025
        -- Worn boards: each lies a little higher or lower, and is a little darker or paler.
        local y = span.y + 0.03 * chance(plank, span.z, 51)
        local light = scaled(builder:light((a + b) / 2, span.y + 0.1, span.z + 0.6), 0.9 + 0.18 * chance(plank, span.z, 52))
        local u = (plank % PLANKS) / PLANKS
        polygon(builder, DECK, light, { { a, y, south, u + PIXEL * 0.1, 0.94 }, { b, y, south, u + PIXEL * 3.9, 0.94 },
            { b, y, north, u + PIXEL * 3.9, 0.08 }, { a, y, north, u + PIXEL * 0.1, 0.08 } })
        plate(builder, 2, scaled(light, 0.8), a, y - THICK, b, y, south)
    end
    for cell = x0, x1 - 1 do
        local light = builder:light(cell + 0.5, span.y - 0.3, south + 0.1)
        plate(builder, 3, light, cell, span.y - THICK - BEAM, cell + 1, span.y - THICK, south - 0.05)
        plate(builder, 1, light, cell, span.y - THICK - BEAM + 0.04, cell + 1, span.y - THICK - 0.05, south - 0.04)
    end
    -- The struts lean out from the rock and hold the beam a third of the way over.
    local foot = math.max(span.water, span.y - STRUT.down)
    for _, side in ipairs({ { x0, 1 }, { x1, -1 } }) do
        local wall, out = side[1], side[2]
        local light = builder:light(wall + out * 0.7, (foot + span.y) / 2, south + 0.1)
        for layer, number in ipairs({ 3, 1 }) do
            local wide = STRUT.wide - (layer - 1) * 0.05
            local z, top = south - 0.09 + layer / 100, span.y - THICK - BEAM
            painted(builder, PICTURES.wall, number, light, { { wall, foot - wide, z }, { wall, foot + wide, z },
                { wall + out * (STRUT.reach - wide), top, z }, { wall + out * (STRUT.reach + wide), top, z } })
        end
    end
    rail(builder, span, north)
    rail(builder, span, south)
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
