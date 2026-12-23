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
local SLAT = { narrow = 4, wide = 6 }
-- The rows its two ropes run in, how high they are strung, near the logs' tops, so that they run on in one line; the least gap between logs; and the pegs in
-- the ground at both ends that the ropes come down to: how far from the edge, how wide, deep and tall, and how high the rope is tied.
local ROPES, STRUNG, GAP, RING = { 3, 11.5 }, 1.8, 1, 18
local PEG = { from = 4, wide = 3, deep = 2.2, tall = 2.6, tied = 0.9 }

function StageHighland.span(builder, span)
    if span.rope then return require("love.render.stage_sky").rope_bridge(builder, span) end
    local x0, x1 = span.x * 16, (span.x1 + 1) * 16
    local function random(at, salt) return chance(at, span.z, salt) end
    -- As many logs as there is room for, the rest shared out among the gaps; none lies on the banks.
    local widths, length = {}, x1 - x0
    local taken = GAP
    while true do
        local wide = SLAT.narrow + math.floor(random(#widths * 5, 51) * (SLAT.wide - SLAT.narrow + 0.99))
        if taken + wide + GAP > length then break end
        widths[#widths + 1], taken = wide, taken + wide + GAP
    end
    local gap = GAP + (length - taken) / (#widths + 1)
    -- A piece of rope from one height to another.
    local function cord(number, light, from, to, first, last, y0, y1)
        painted(builder, PICTURES.wall, number, light, { { from * PIXEL, span.y + y0 * PIXEL, span.z + last * PIXEL }, { to * PIXEL, span.y + y1 * PIXEL, span.z + last * PIXEL },
            { to * PIXEL, span.y + y1 * PIXEL, span.z + first * PIXEL }, { from * PIXEL, span.y + y0 * PIXEL, span.z + first * PIXEL } })
    end
    for _, bank in ipairs({ { x0, -1, x0 + gap }, { x1, 1, x1 - gap } }) do
        local edge, way, log = bank[1], bank[2], bank[3]
        local light = builder:light(edge / 16 + way * 0.3, span.y + 0.1, span.z + 0.6)
        for _, row in ipairs(ROPES) do
            local peg, high = edge + way * PEG.from, STRUNG + 0.3
            local function run(number, near, far, first, last, y0, y1)
                if way > 0 then cord(number, light, near, far, first, last, y0, y1) else cord(number, light, far, near, first, last, y1, y0) end
            end
            run(3, log - way * 0.2, edge + way * 0.5, row, row + 1.2, high, high)
            run(3, edge + way * 0.5, peg, row, row + 1.2, high, PEG.tied)
            -- The peg: a square stake, inked round, its top lit, the rope tied round it low down.
            local half, south = PEG.wide / 2, row + 0.6 + PEG.deep / 2
            local function face(number, west, east, low, tall, lift)
                local z = span.z + (south + lift) * PIXEL
                painted(builder, PICTURES.wall, number, light, { { (peg + west) * PIXEL, span.y + low * PIXEL, z }, { (peg + east) * PIXEL, span.y + low * PIXEL, z },
                    { (peg + east) * PIXEL, span.y + tall * PIXEL, z }, { (peg + west) * PIXEL, span.y + tall * PIXEL, z } })
            end
            face(3, -half, half, 0, PEG.tall, 0)
            face(1, 0.6 - half, 0, 0.2, PEG.tall, 0.06)
            face(2, 0, half - 0.6, 0.2, PEG.tall, 0.06)
            face(3, -half, half, PEG.tied - 0.5, PEG.tied + 0.5, 0.12)
            cord(3, light, peg - half, peg + half, south - PEG.deep, south, PEG.tall, PEG.tall)
            cord(0, light, peg - half + 0.6, peg + half - 0.6, south - PEG.deep + 0.6, south, PEG.tall + 0.06, PEG.tall + 0.06)
        end
    end
    local at = x0 + gap
    for index, wide in ipairs(widths) do
        local a, b, middle, r = at, at + wide, at + wide / 2, wide / 2
        local back, south = math.floor(random(at, 52) * 2), 16 - math.floor(random(at, 53) * 2)
        local light = scaled(builder:light(middle / 16, span.y + 0.1, span.z + 0.6), 0.92 + 0.2 * random(at, 55))
        -- A strip of the log's round back, from column `from` to `to` of it and from row to row, `off` pixels off the wood.
        local function strip(number, lit, from, to, first, last, off, least)
            local function rim(x) return span.y + (math.max(least or 0, math.sqrt(math.max(0, r * r - (x - middle) * (x - middle)))) + off) * PIXEL end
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
        -- Two thin dark ropes go over its back and on across the gap to the next, a glint on their twist.
        for _, row in ipairs(ROPES) do
            strip(3, light, 0, wide, row, row + 1.2, 0.3, STRUNG)
            strip(2, light, 1 + index % 2, 2 + index % 2, row + 0.1, row + 0.6, 0.4, STRUNG)
            if index < #widths then
                local high = STRUNG + 0.3
                cord(3, light, b - 0.2, b + gap + 0.2, row, row + 1.2, high, high)
                cord(2, light, b + 0.2, b + 1, row + 0.1, row + 0.6, high + 0.1, high + 0.1)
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
