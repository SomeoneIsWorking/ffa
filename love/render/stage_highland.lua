-- What the western mountains have of their own: the plank bridge across the great fall, mountain thistles, beds of
-- flowers, and ivy in rock nobody climbs. Shapes are designed here as in love/render/stage_models.lua.
local StageModels = require("love.render.stage_models")

local StageHighland = {}

local PICTURES = StageModels.PICTURES
local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled
-- FFA's bed of flowers.
local FLOWERS = 0x4A
local PIXEL = 1 / 16

StageHighland.ivy = require("love.render.stage_vine").vine

-- The bridge from west to east, after FFA's: uneven round logs with gaps between them, strung on ropes, no rail. It is laid out in
-- FFA's pixels, but no log is like the next: all numbers here are pixels, and heights are in pixels too.
local SLAT = { narrow = 4, wide = 5, rest = 5 }
-- Its ropes: the row each runs in, how thick it is, its own colour and that of the glint on its twist. The brown ones run along both sides.
local ROPES, GAP, RING = { { 0.7, 1.5, 2, 1 }, { 4, 1, 3, 2 }, { 11, 1, 3, 2 }, { 14.2, 1.5, 2, 1 } }, { wide = 1.25, sag = 0.7 }, 18

function StageHighland.span(builder, span)
    if span.rope then return require("love.render.stage_sky").rope_bridge(builder, span) end
    local x0, x1 = span.x * 16 - SLAT.rest, (span.x1 + 1) * 16 + SLAT.rest
    local function random(at, salt) return chance(at, span.z, salt) end
    local at, index = x0, 0
    while at + SLAT.narrow <= x1 do
        index = index + 1
        local wide = math.min(x1 - at, SLAT.narrow + math.floor(random(at, 51) * (SLAT.wide - SLAT.narrow + 0.99)))
        local a, b, middle, r = at, at + wide, at + wide / 2, wide / 2
        local back, south = math.floor(random(at, 52) * 2), 16 - math.floor(random(at, 53) * 2)
        local light = scaled(builder:light(middle / 16, span.y + 0.1, span.z + 0.6), 0.92 + 0.2 * random(at, 55))
        -- A strip of the log's round back, from column `from` to `to` of it and from row to row, `off` pixels off the wood.
        local function strip(number, lit, from, to, first, last, off)
            local function rim(x) return span.y + (math.sqrt(math.max(0, r * r - (x - middle) * (x - middle))) + off) * PIXEL end
            for column = from, to - 0.01 do
                local x, along = a + column, math.min(a + to, a + column + 1)
                painted(builder, PICTURES.wall, number, lit, { { x * PIXEL, rim(x), span.z + last * PIXEL }, { along * PIXEL, rim(along), span.z + last * PIXEL },
                    { along * PIXEL, rim(along), span.z + first * PIXEL }, { x * PIXEL, rim(x), span.z + first * PIXEL } })
            end
        end
        -- Inked at its sides, lit down the west, dark down the east, worn here and there.
        strip(3, light, 0, wide, back, south + 0.6, 0)
        strip(1, light, 0.8, wide - 0.8, back + 1, south - 0.4, 0.08)
        strip(2, light, wide - 1.8, wide - 0.8, back + 1, south - 0.4, 0.14)
        local lit = 3 + math.floor(random(at, 57) * 5)
        strip(0, light, 1, 2, back + 1, back + 1 + lit, 0.14)
        if random(at, 58) > 0.4 then strip(0, light, 1, 2, back + 3 + lit, back + 4 + lit, 0.14) end
        if random(at, 59) > 0.45 then
            local row = back + 5 + math.floor(random(at, 60) * 4)
            strip(2, light, 2, 3, row, row + 1 + math.floor(random(at, 61) * 3), 0.16)
        end
        -- Its sawn end: bark, pale wood, a ring.
        for layer, face in ipairs({ { 3, r }, { 1, r - 0.75 }, { 2, r * 0.5 }, { 0, r * 0.26 } }) do
            local points = {}
            for step = 0, RING - 1 do
                local angle = step * 2 * math.pi / RING
                points[#points + 1] = { (middle + math.cos(angle) * face[2]) * PIXEL, span.y + math.sin(angle) * face[2] * PIXEL, span.z + (south + 0.4 + layer * 0.06) * PIXEL }
            end
            painted(builder, PICTURES.wall, face[1], scaled(light, 0.95), points)
        end
        -- The ropes go over its back and hang across the gap to the next.
        local gap = GAP.wide
        for _, rope in ipairs(ROPES) do
            local row, thick, colour, glint = rope[1], rope[2], rope[3], rope[4]
            local ink = colour == 3 and 0 or 0.5
            local twist = 1 + index % 2
            strip(3, light, 0, wide, row - ink, row + thick + ink, 0.3)
            if ink > 0 then strip(colour, light, 0, wide, row, row + thick, 0.38) end
            for step = twist, wide - 1, 2 do strip(glint, light, step, step + 1, row, row + thick * 0.55, 0.46) end
            if b + gap + SLAT.narrow <= x1 then
                local y = span.y - GAP.sag * PIXEL
                local function across(number, from, to, first, last, up)
                    painted(builder, PICTURES.wall, number, light, { { from * PIXEL, y + up * PIXEL, span.z + last * PIXEL }, { to * PIXEL, y + up * PIXEL, span.z + last * PIXEL },
                        { to * PIXEL, y + up * PIXEL, span.z + first * PIXEL }, { from * PIXEL, y + up * PIXEL, span.z + first * PIXEL } })
                end
                across(3, b - 1, b + gap + 1, row - ink, row + thick + ink + 0.3, 0)
                if ink > 0 then across(colour, b - 1, b + gap + 1, row, row + thick, 0.08) end
                across(glint, b + 0.1, b + 0.9, row, row + thick * 0.55, 0.16)
            end
        end
        at = b + gap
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
