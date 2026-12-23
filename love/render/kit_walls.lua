-- The faces of a dungeon's walls, by the wall its look names. Each function covers one cell's width of a face that looks
-- south, from `low` to `high`, at `z`; `lit(x, y)` gives the light there. `broad` is true on a room's far wall, which also
-- has a foot and a head.
local Paint = require("love.render.kit_paint")

local Walls = {}

local LAYER, chance, scaled, plate, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.polygon
local JOINT = 0.03

-- Coursed blocks breaking joints: `wide` is how many to a cell, `shades` { block, arris, joint }.
local function courses(builder, role, x, low, high, z, lit, tall, wide, shades, salt)
    plate(builder, role, shades[3], lit(x + 0.5, (low + high) / 2), x, low, x + 1, high, z)
    local count = math.max(1, math.floor((high - low) / tall + 0.5))
    tall = (high - low) / count
    for course = 0, count - 1 do
        local y0, y1 = low + course * tall + JOINT / 2, low + (course + 1) * tall - JOINT / 2
        local shift = (course + math.floor(low * 7)) % 2 / 2 / wide
        for block = 0, wide do
            local a, b = math.max(0, block / wide - shift), math.min(1, (block + 1) / wide - shift)
            if b - a > 0.02 then
                -- Halves of one block on either side of a cell's edge are one colour.
                local own = math.floor((x + (block + 0.5) / wide - shift) * wide * 2 + 0.5)
                local light = scaled(lit(x + (a + b) / 2, (y0 + y1) / 2), 0.88 + 0.24 * chance(own, course, salt))
                local left, right = a == 0 and shift > 0 and x or x + a + JOINT / 2, b == 1 and shift > 0 and x + 1 or x + b - JOINT / 2
                plate(builder, role, shades[1], light, left, y0, right, y1, z + LAYER)
                plate(builder, role, shades[2], scaled(light, 0.9), left, y1 - math.min(0.04, tall * 0.16), right, y1, z + LAYER * 2)
            end
        end
    end
end

-- A moulding along the wall: a dark band, its face and its lit edge.
local function moulding(builder, role, lit, x, low, high, z, out, shade)
    local light = lit(x + 0.5, high)
    plate(builder, role, 3, light, x, low, x + 1, high, z + out)
    plate(builder, role, shade, light, x, low + 0.025, x + 1, high - 0.015, z + out + LAYER)
    plate(builder, role, math.max(0, shade - 1), light, x, high - 0.06, x + 1, high - 0.015, z + out + LAYER * 2)
    Paint.lie(builder, role, math.max(0, shade - 1), light, x, x + 1, z, z + out, high)
end

local function pilaster(builder, role, lit, x, low, high, z, half)
    local light = lit(x, (low + high) / 2)
    plate(builder, role, 3, light, x - half - 0.02, low, x + half + 0.02, high, z + 0.05)
    plate(builder, role, 2, light, x - half, low, x + half, high, z + 0.05 + LAYER)
    plate(builder, role, 1, light, x - half, low, x - half + 0.06, high, z + 0.05 + LAYER * 2)
    for _, band in ipairs({ { low, low + 0.18 }, { high - 0.2, high } }) do
        plate(builder, role, 3, light, x - half - 0.07, band[1], x + half + 0.07, band[2], z + 0.07)
        plate(builder, role, 1, light, x - half - 0.05, band[1] + 0.02, x + half + 0.05, band[2] - 0.02, z + 0.07 + LAYER)
    end
end

function Walls.ashlar(builder, x, low, high, z, lit, broad)
    courses(builder, "wall", x, low, high, z, lit, 0.4, 2, { 2, 1, 3 }, 11)
    if broad then
        moulding(builder, "trim", lit, x, low, low + 0.26, z, 0.06, 2)
        if x % 2 == 0 then pilaster(builder, "trim", lit, x, low + 0.26, high - 0.2, z, 0.13) end
        moulding(builder, "trim", lit, x, high - 0.22, high, z, 0.1, 2)
    end
end

function Walls.brick(builder, x, low, high, z, lit, broad)
    courses(builder, "wall", x, low, high, z, lit, 0.2, 2, { 2, 1, 3 }, 21)
    if broad then
        moulding(builder, "trim", lit, x, low, low + 0.2, z, 0.05, 2)
        moulding(builder, "trim", lit, x, low + 1.05, low + 1.2, z, 0.05, 2)
        moulding(builder, "trim", lit, x, high - 0.18, high, z, 0.08, 2)
    end
end

-- A ship's side from within: broad planks on heavy ribs, bolted through.
function Walls.hull(builder, x, low, high, z, lit, broad)
    plate(builder, "wood", 3, lit(x + 0.5, (low + high) / 2), x, low, x + 1, high, z)
    local count = math.max(1, math.floor((high - low) / 0.32 + 0.5))
    local tall = (high - low) / count
    for plank = 0, count - 1 do
        local y, joint = low + plank * tall, (x + plank) % 3 == 0 and 0.02 or 0
        local light = scaled(lit(x + 0.5, y + tall / 2), 0.86 + 0.22 * chance(math.floor((x + plank) / 3), plank, 25))
        plate(builder, "wood", 2, light, x + joint, y + 0.02, x + 1, y + tall - 0.02, z + LAYER); plate(builder, "wood", 1, light, x + joint, y + tall - 0.06, x + 1, y + tall - 0.02, z + LAYER * 2)
    end
    if not broad then return end
    moulding(builder, "wood", lit, x, low, low + 0.2, z, 0.06, 1); moulding(builder, "wood", lit, x, high - 0.2, high, z, 0.1, 1)
    if x % 2 == 0 then
        pilaster(builder, "wood", lit, x, low + 0.2, high - 0.18, z, 0.11)
        for bolt = 0, 2 do Paint.round(builder, "iron", 0, lit(x, 1.2), x + 0.02, low + 0.6 + bolt * 0.6, z + 0.05 + LAYER * 3, 0.035, 6) end
    end
end

-- A great house: papered above a wainscot of framed panels.
function Walls.panel(builder, x, low, high, z, lit, broad)
    local rail = broad and low + 0.95 or high
    plate(builder, "wood", 3, lit(x + 0.5, low + 0.4), x, low, x + 1, rail, z)
    for part = 0, 1 do
        local a, b = x + part / 2 + 0.05, x + part / 2 + 0.45
        local light = lit((a + b) / 2, low + 0.5)
        plate(builder, "wood", 2, light, a - 0.03, low + 0.12, b + 0.03, rail - 0.08, z + LAYER)
        if rail - low > 0.5 then
            plate(builder, "wood", 3, light, a + 0.05, low + 0.22, b - 0.05, rail - 0.18, z + LAYER * 2)
            plate(builder, "wood", 2, scaled(light, 1.12), a + 0.07, low + 0.22, b - 0.05, rail - 0.21, z + LAYER * 3)
        end
        plate(builder, "wood", 1, light, a - 0.03, rail - 0.11, b + 0.03, rail - 0.08, z + LAYER * 2)
    end
    if not broad then return end
    plate(builder, "cloth", 2, lit(x + 0.5, rail + 0.6), x, rail, x + 1, high, z)
    for stripe = 0, 3 do
        local at = x + stripe / 4 + 0.125
        local light = lit(at, rail + 0.7)
        if stripe % 2 == 0 then plate(builder, "cloth", 1, scaled(light, 0.72), at - 0.045, rail, at + 0.045, high, z + LAYER)
        else for flower = 0, 3 do Paint.round(builder, "gold", 2, scaled(light, 0.9), at, rail + 0.28 + flower * 0.4, z + LAYER * 2, 0.045, 4) end end
    end
    moulding(builder, "wood", lit, x, rail - 0.02, rail + 0.1, z, 0.05, 1)
    moulding(builder, "wood", lit, x, high - 0.18, high, z, 0.1, 2)
    -- Three bays, the middle one round the door.
    if x % 10 == 1 or x % 10 == 3 or x % 10 == 7 or x % 10 == 9 then pilaster(builder, "wood", lit, x, rail + 0.1, high - 0.16, z, 0.08) end
end

function Walls.marble(builder, x, low, high, z, lit, broad)
    courses(builder, "wall", x, low, high, z, lit, 0.65, 1, { 1, 0, 2 }, 31)
    for vein = 0, 1 do
        local y = low + (high - low) * chance(x, vein, 32)
        Paint.bar(builder, "wall", 2, lit(x + 0.5, y), x + 0.1, y, z + LAYER * 3, x + 0.75, math.min(high - 0.05, y + 0.3), z + LAYER * 3, 0.02)
    end
    if broad then
        moulding(builder, "trim", lit, x, low, low + 0.3, z, 0.07, 1)
        moulding(builder, "gold", lit, x, high - 0.42, high - 0.34, z, 0.05, 1)
        moulding(builder, "trim", lit, x, high - 0.24, high, z, 0.12, 1)
        if x % 2 == 0 then
            pilaster(builder, "trim", lit, x, low + 0.3, high - 0.2, z, 0.17)
            for flute = -1, 1 do plate(builder, "trim", 3, lit(x, 1), x + flute * 0.09 - 0.012, low + 0.55, x + flute * 0.09 + 0.012, high - 0.5, z + 0.05 + LAYER * 3) end
        end
    end
end

-- Rough stones as FFA draws a cave: rounded lumps, light on their upper west sides, the dark between them.
local function stones(builder, role, x, low, high, z, lit, size, shades, salt)
    plate(builder, role, 3, scaled(lit(x + 0.5, (low + high) / 2), 0.8), x, low, x + 1, high, z)
    local rows = math.max(1, math.floor((high - low) / size + 0.5))
    local tall = (high - low) / rows
    for row = 0, rows - 1 do
        for column = 0, 2 do
            local seed_x, seed_y = x * 3 + column, row + math.floor(low * 5)
            local cx = x + (column + 0.5 + (row % 2 == 0 and 0.18 or -0.18)) / 3
            local cy = low + (row + 0.5) * tall + (chance(seed_x, seed_y, salt) - 0.5) * tall * 0.25
            local rx, ry = 0.17 + 0.05 * chance(seed_x, seed_y, salt + 1), tall * (0.44 + 0.12 * chance(seed_x, seed_y, salt + 2))
            local light = scaled(lit(cx, cy), 0.86 + 0.26 * chance(seed_x, seed_y, salt + 3))
            for ring, look in ipairs({ { shades[1], 1, 0, 0 }, { shades[2], 0.66, -0.035, 0.05 }, { shades[3], 0.26, -0.06, 0.09 } }) do
                local points = {}
                if ring < 3 or chance(seed_x, seed_y, salt + 4) > 0.45 then
                    for step = 0, 6 do
                        local angle = step * 2 * math.pi / 7 + chance(seed_x, seed_y, salt + 5)
                        local out = look[2] * (0.88 + 0.22 * chance(seed_x + step, seed_y, salt + 6))
                        points[#points + 1] = { cx + look[3] + math.cos(angle) * rx * out, math.max(low, math.min(high, cy + look[4] + math.sin(angle) * ry * out)),
                            z + (ring - 1) * LAYER + 0.02 + 0.05 * (1 - look[2]) }
                    end
                    polygon(builder, role, look[1], light, points)
                end
            end
        end
    end
end

function Walls.rock(builder, x, low, high, z, lit, broad)
    stones(builder, "wall", x, low, high, z, lit, 0.42, { 2, 1, 0 }, 41)
    if broad then
        -- Fallen lumps along the foot, and a tooth of rock hanging from the brow here and there.
        for lump = 0, 1 do
            local at = x + 0.2 + 0.6 * lump + 0.2 * chance(x, lump, 45)
            Paint.boulder(builder, "wall", at, low, z + 0.04, 0.13 + 0.1 * chance(x, lump, 46), 0.12 + 0.14 * chance(x, lump, 47), x + lump)
        end
        if chance(x, 1, 48) > 0.5 then
            local at, light = x + 0.3 + 0.4 * chance(x, 2, 48), lit(x + 0.5, high - 0.3)
            polygon(builder, "wall", 2, light, { { at - 0.12, high, z + 0.12 }, { at + 0.02, high - 0.62, z + 0.12 }, { at + 0.13, high, z + 0.12 } })
            polygon(builder, "wall", 1, light, { { at - 0.12, high, z + 0.13 }, { at + 0.02, high - 0.62, z + 0.13 }, { at - 0.01, high, z + 0.13 } })
        end
    end
end

function Walls.ice(builder, x, low, high, z, lit, broad)
    stones(builder, "glass", x, low, high, z, lit, 0.55, { 1, 0, 0 }, 51)
    if broad then
        for icicle = 0, 4 do
            local at, long = x + 0.1 + icicle * 0.2, 0.2 + 0.55 * chance(x, icicle, 53)
            local light = lit(at, high - 0.3)
            polygon(builder, "glass", 1, light, { { at - 0.07, high, z + 0.14 }, { at, high - long, z + 0.14 }, { at + 0.07, high, z + 0.14 } })
            polygon(builder, "glass", 0, light, { { at - 0.07, high, z + 0.15 }, { at, high - long, z + 0.15 }, { at - 0.01, high, z + 0.15 } })
        end
        for lump = 0, 1 do Paint.boulder(builder, "bone", x + 0.25 + lump * 0.5, low, z + 0.02, 0.24, 0.12, x * 2 + lump, { 1, 0, 0 }) end
    end
end

function Walls.crystal(builder, x, low, high, z, lit, broad)
    stones(builder, "wall", x, low, high, z, lit, 0.42, { 2, 1, 1 }, 61)
    if not broad then return end
    for shard = 0, 2 do
        if chance(x, shard, 62) > 0.35 then
            local at = x + 0.15 + shard * 0.33
            Paint.spike(builder, "glass", at, low, z + 0.1, 0.08 + 0.05 * chance(x, shard, 63), 0.35 + 0.85 * chance(x, shard, 64), (chance(x, shard, 65) - 0.5) * 0.4, 0.05, { 0, 1, 2 })
        end
    end
end

-- The inside of a living tree: ridged bark, knots, a root along the foot.
function Walls.bark(builder, x, low, high, z, lit, broad)
    plate(builder, "wood", 3, lit(x + 0.5, (low + high) / 2), x, low, x + 1, high, z)
    for ridge = 0, 4 do
        local a, lean = x + ridge / 5 + 0.02, (chance(x, ridge, 71) - 0.5) * 0.1
        local light = scaled(lit(a, (low + high) / 2), 0.86 + 0.24 * chance(x, ridge, 72))
        polygon(builder, "wood", 2, light, { { a, low, z + 0.04 }, { a + 0.15, low, z + 0.04 }, { a + 0.14 + lean, high, z + 0.04 }, { a + 0.02 + lean, high, z + 0.04 } })
        polygon(builder, "wood", 1, light, { { a, low, z + 0.05 }, { a + 0.05, low, z + 0.05 }, { a + 0.05 + lean, high, z + 0.05 }, { a + 0.02 + lean, high, z + 0.05 } })
    end
    if broad and chance(x, 3, 73) > 0.55 then
        local y, light = low + 0.7 + chance(x, 4, 73), lit(x + 0.5, 1)
        Paint.round(builder, "wood", 3, light, x + 0.5, y, z + 0.07, 0.17, 9, 0.23)
        Paint.round(builder, "wood", 1, light, x + 0.5, y, z + 0.08, 0.13, 9, 0.18)
        Paint.round(builder, "wood", 3, light, x + 0.5, y, z + 0.09, 0.07, 9, 0.11)
    end
end

return Walls
