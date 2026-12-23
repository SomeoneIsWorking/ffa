-- FFA's log bridges: round logs strung on two thin dark ropes, which are tied to a stake at each bank. One runs from west to
-- east (`span`), its logs seen end on, the other from north to south (`bridge`), its logs lying across the way.
local Stage = require("love.world.stage")
local StageModels = require("love.render.stage_models")

local StageLogBridge = {}

local PICTURES = StageModels.PICTURES
local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled
local PIXEL = 1 / 16

-- The bridge from west to east, after FFA's: uneven round logs with gaps between them, strung on ropes, no rail. It is laid out in
-- FFA's pixels, but no log is like the next: all numbers here are pixels, and heights are in pixels too.
local SLAT = { narrow = 4, wide = 6 }
-- The rows its two ropes run in, how high they are strung, near the logs' tops, so that they run on in one line; the least gap between logs; and the pegs in
-- the ground at both ends that the ropes come down to: how far from the edge, how wide, deep and tall, and how high the rope is tied.
local ROPES, STRUNG, GAP, RING = { 3, 11.5 }, 1.8, 1, 18
local PEG = { from = 4, wide = 3, deep = 2.2, tall = 2.6, tied = 0.9 }

-- A square stake in the ground, inked round, its top lit, the rope tied round it low down: its middle and its south face, in pixels.
local function stake(builder, light, middle, ground, south)
    local half = PEG.wide / 2
    local function face(number, west, east, low, tall, lift)
        local z = (south + lift) * PIXEL
        painted(builder, PICTURES.wall, number, light, { { (middle + west) * PIXEL, ground + low * PIXEL, z }, { (middle + east) * PIXEL, ground + low * PIXEL, z },
            { (middle + east) * PIXEL, ground + tall * PIXEL, z }, { (middle + west) * PIXEL, ground + tall * PIXEL, z } })
    end
    face(3, -half, half, 0, PEG.tall + 0.1, 0)
    face(1, 0.6 - half, 0, 0.2, PEG.tall + 0.1, 0.06)
    face(2, 0, half - 0.6, 0.2, PEG.tall + 0.1, 0.06)
    face(3, -half, half, PEG.tied - 0.5, PEG.tied + 0.5, 0.12)
    for layer, top in ipairs({ { 3, 0 }, { 0, 0.6 } }) do
        local y = ground + (PEG.tall + layer * 0.05) * PIXEL
        painted(builder, PICTURES.wall, top[1], light, { { (middle - half + top[2]) * PIXEL, y, south * PIXEL }, { (middle + half - top[2]) * PIXEL, y, south * PIXEL },
            { (middle + half - top[2]) * PIXEL, y, (south - PEG.deep + top[2]) * PIXEL }, { (middle - half + top[2]) * PIXEL, y, (south - PEG.deep + top[2]) * PIXEL } })
    end
end

-- As many logs as a length has room for, the rest shared out among the gaps; none lies on the banks.
local function laid(length, widest, random)
    local widths, taken = {}, GAP
    while true do
        local wide = SLAT.narrow + math.floor(random(#widths * 5, 51) * (widest - SLAT.narrow + 0.99))
        if taken + wide + GAP > length then break end
        widths[#widths + 1], taken = wide, taken + wide + GAP
    end
    return widths, GAP + (length - taken) / (#widths + 1)
end

function StageLogBridge.span(builder, span)
    if span.rope then return require("love.render.stage_sky").rope_bridge(builder, span) end
    local x0, x1 = span.x * 16, (span.x1 + 1) * 16
    local function random(at, salt) return chance(at, span.z, salt) end
    local widths, gap = laid(x1 - x0, SLAT.wide, random)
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
            stake(builder, light, peg, span.y, span.z * 16 + row + 0.6 + PEG.deep / 2)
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

-- A log lying across the way, from its north side over its back to its south side: ink, light, wood, dark, ink, by degrees.
local BANDS = { { 3, 20, 55 }, { 0, 55, 80 }, { 1, 80, 145 }, { 2, 145, 180 }, { 3, 180, 215 } }
-- The columns its ropes run in, and how near the water their stakes stand.
local COLUMNS, NEAR = { 2.6, 12.2 }, 2

-- The bridge from north to south runs straight from bank to bank: an arch would crowd its northern logs and part the southern ones.
function StageLogBridge.bridge(builder, bridge)
    local function random(at, salt) return chance(at + bridge.z0 * 3, bridge.x, salt) end
    local rows = bridge.z1 - bridge.z0
    local rise = bridge.south.level - bridge.north.level
    -- Laid out along its slope.
    local length = 16 * math.sqrt(rows * rows + rise * rise)
    -- How far the ropes lean over the logs where the way goes down.
    local slope = math.atan2(-rise, rows)
    local widths, gap = laid(length, SLAT.narrow, random)
    local west = bridge.x * 16
    local function deck(at) return (bridge.z0 + rows * at / length) * 16, Stage.bridge_height(bridge, at / length) * 16 end
    -- What the ropes run over, from bank to bank: z and height, in pixels.
    local way = { { bridge.z0 * 16 - NEAR, bridge.north.level * 16 + PEG.tied }, { bridge.z0 * 16 - 0.5, bridge.north.level * 16 + STRUNG } }
    local at = gap
    for index, wide in ipairs(widths) do
        local r = wide / 2
        local z, y = deck(at + r)
        local light = scaled(builder:light(bridge.x + 0.5, y * PIXEL + 0.1, z * PIXEL), 0.92 + 0.2 * random(index, 55))
        local from, to = west + math.floor(random(index, 52) * 2), west + 16 - math.floor(random(index, 53) * 2)
        local function strip(number, x0, x1, first, last, off)
            for part = 0, 3 do
                local a, b = math.rad(first + (last - first) * part / 4), math.rad(first + (last - first) * (part + 1) / 4)
                local ay, az = (y + math.sin(a) * (r + off)) * PIXEL, (z - math.cos(a) * (r + off)) * PIXEL
                local by, bz = (y + math.sin(b) * (r + off)) * PIXEL, (z - math.cos(b) * (r + off)) * PIXEL
                painted(builder, PICTURES.wall, number, light, { { x0 * PIXEL, by, bz }, { x1 * PIXEL, by, bz }, { x1 * PIXEL, ay, az }, { x0 * PIXEL, ay, az } })
            end
        end
        strip(3, from, to, 20, 215, 0)
        for _, band in ipairs(BANDS) do
            if band[1] ~= 3 then strip(band[1], from + 1, to - 1, band[2], band[3], 0.08) end
        end
        -- Its light broken here and there, and a worn place.
        local worn = from + 4 + math.floor(random(index * 7, 57) * 6)
        strip(1, worn, worn + 1 + math.floor(random(index, 58) * 2), 55, 80, 0.14)
        worn = from + 4 + (index * 5 + math.floor(random(0, 60) * 3)) % 8
        strip(2, worn, worn + 2, 110, 145, 0.14)
        for _, angle in ipairs({ 50, 75, 100, 130 }) do
            local over = math.rad(angle) + slope
            way[#way + 1] = { z - math.cos(over) * (r + 0.3), y + math.sin(over) * (r + 0.3) }
        end
        at = at + wide + gap
    end
    way[#way + 1] = { bridge.z1 * 16 + 0.5, bridge.south.level * 16 + STRUNG }
    way[#way + 1] = { bridge.z1 * 16 + NEAR, bridge.south.level * 16 + PEG.tied }
    for _, column in ipairs(COLUMNS) do
        local x0, x1 = (west + column) * PIXEL, (west + column + 1.2) * PIXEL
        for index = 1, #way - 1 do
            local a, b = way[index], way[index + 1]
            local light = builder:light(x0, a[2] * PIXEL + 0.1, a[1] * PIXEL)
            painted(builder, PICTURES.wall, 3, light, { { x0, b[2] * PIXEL, b[1] * PIXEL }, { x1, b[2] * PIXEL, b[1] * PIXEL }, { x1, a[2] * PIXEL, a[1] * PIXEL }, { x0, a[2] * PIXEL, a[1] * PIXEL } })
        end
        for _, bank in ipairs({ { bridge.z0 * 16 - NEAR, bridge.north.level }, { bridge.z1 * 16 + NEAR + PEG.deep, bridge.south.level } }) do
            stake(builder, builder:light(x0, bank[2] + 0.1, bank[1] * PIXEL), west + column + 0.6, bank[2], bank[1])
        end
    end
end

return StageLogBridge
