-- The columned halls: fluted columns on carved bases under a stone beam, balustrades, the moulded edge of a raised floor, floors of
-- inlaid marble with their bronze stars, iron lattices, doors and banners. FFA draws the halls from above and cuts the columns
-- off at the screen's edge; their capitals, the beam and everything's depth are designed here.
local StageModels = require("love.render.stage_models")

local StageTemple = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

-- FFA's shaft and base in halves, its star, its lattice, and a balustrade picture that holds all four colours.
local SHAFT, BASE, STAR, BARS, STONE = { 0x0D, 0x0E }, { 0x1D, 0x1E }, 0x59, 0x1F, 0x3F
-- A picture these halls never show, whose class colours cloth and glass (`colour slate $39`).
local CLOTH, BRICK = 0x39, 0x55
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local LAYER = 0.014
-- What hangs on a wall stands clear of its bricks, which reach this far out of their cell.
local PROUD = 1.15
local SIDES = 22
local COLUMN = { shaft = 0.8, base = 1.05, neck = 0.62, plinth = 0.24, plinth_reach = 0.98 }
local RAIL = { foot = 0.16, cap = 0.15, deep = 0.34, back = 0.3 }

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function slab(builder, id, number, light, x0, x1, y, front, back)
    painted(builder, id, number, light, { { x0, y, front }, { x1, y, front }, { x1, y, back }, { x0, y, back } })
end

-- A block of dressed stone: dark joint, lit top edge.
local function block(builder, light, x0, x1, y0, y1, front, back, number)
    plate(builder, STONE, BLACK, light, x0, y0, x1, y1, front)
    plate(builder, STONE, number or LIGHT, light, x0 + 0.02, y0 + 0.02, x1 - 0.02, y1 - 0.02, front + LAYER)
    slab(builder, STONE, WHITE, light, x0, x1, y1, front + LAYER, back)
end

local function radius_of(column) return (column.x1 - column.x + 1) / 2 end

local function pillar(builder, work)
    local radius, y = radius_of(work), work.y
    local x, z, high = work.x + radius, work.z + 1 - radius, work.high
    local shaft = radius * COLUMN.shaft
    local function at(angle, out, up) return { x - math.cos(angle) * out, y + up, z + math.sin(angle) * out } end
    -- Light is read before the column, not inside it.
    local lights = {}
    for step = 0, 2 do lights[step] = builder:light(x - 0.3, y + 0.5 + step * high * 0.4, z + radius + 0.35) end
    -- The square plinth it stands on.
    local reach = radius * COLUMN.plinth_reach
    block(builder, lights[0], x - reach, x + reach, y, y + COLUMN.plinth, z + reach, z - reach)
    -- Rings from the plinth up: { reach, height, picture row }, wearing FFA's carved base, then its fluted shaft.
    local foot = COLUMN.plinth
    local base = { { 0.93, foot, 0.72 }, { 1.0, foot + 0.2, 0.52 }, { 0.97, foot + 0.5, 0.3 }, { 0.88, foot + 0.72, 0.12 }, { COLUMN.shaft, COLUMN.base, 0.04 } }
    local top = high - 0.75
    local shafts = { { COLUMN.shaft, COLUMN.base, 0.95 } }
    for part = 1, 4 do shafts[#shafts + 1] = { COLUMN.shaft * (1 - 0.02 * part), COLUMN.base + (top - COLUMN.base) * part / 4, 0.05 } end
    for side = 0, SIDES - 1 do
        local a, b = side * math.pi / SIDES, (side + 1) * math.pi / SIDES
        local half = side < SIDES / 2 and 1 or 2
        local function u(angle)
            local across = 1 - math.cos(angle)
            return math.max(0.02, math.min(0.98, half == 1 and across or across - 1))
        end
        for _, skin in ipairs({ { base, BASE }, { shafts, SHAFT } }) do
            for ring = 1, #skin[1] - 1 do
                local low, up = skin[1][ring], skin[1][ring + 1]
                local p, q, r, s = at(a, low[1] * radius, low[2]), at(b, low[1] * radius, low[2]), at(b, up[1] * radius, up[2]), at(a, up[1] * radius, up[2])
                local v0, v1 = skin[2] == SHAFT and 0.05 or up[3], skin[2] == SHAFT and 0.95 or low[3]
                p[4], p[5], q[4], q[5], r[4], r[5], s[4], s[5] = u(a), v1, u(b), v1, u(b), v0, u(a), v0
                polygon(builder, skin[2][half], scaled(lights[skin[2] == SHAFT and (ring > 2 and 2 or 1) or 0], 1.05), { p, q, r, s })
            end
        end
        local function band(number, low, up, out_low, out_up)
            painted(builder, STONE, number, lights[2], { at(a, out_low, low), at(b, out_low, low), at(b, out_up, up), at(a, out_up, up) })
        end
        -- The necking, and the bell of the capital with a leaf on every other side.
        band(BLACK, COLUMN.base - 0.02, COLUMN.base + 0.05, shaft + 0.03, shaft + 0.03)
        band(BLACK, top - 0.06, top, shaft + 0.02, shaft + 0.03)
        band(WHITE, top, top + 0.1, shaft + 0.05, shaft + 0.05)
        band(DARK, top + 0.1, high - 0.18, shaft * 0.98, radius * 1.02)
        if side % 2 == 0 then
            local middle = (a + b) / 2
            painted(builder, STONE, LIGHT, lights[2], { at(a - 0.02, shaft + 0.02, top + 0.1), at(b + 0.02, shaft + 0.02, top + 0.1), at(middle, radius * 1.1, high - 0.2) })
        end
    end
    block(builder, lights[2], x - radius * 1.1, x + radius * 1.1, y + high - 0.18, y + high, z + radius * 1.1, z - radius * 1.1)
    -- Its top, where no beam lies on it: a sunk panel and a carved boss.
    local sky = builder:light(x, y + high + 0.3, z)
    for ring, number in ipairs({ DARK, LIGHT }) do
        local reach = radius * (1.02 - ring * 0.07)
        slab(builder, STONE, number, scaled(sky, 0.86), x - reach, x + reach, y + high + ring * 0.004, z + reach, z - reach)
    end
    local rings = { { 0.62, 0 }, { 0.6, 0.14 }, { 0.44, 0.34 }, { 0.2, 0.46 }, { 0, 0.5 } }
    for ring = 1, #rings - 1 do
        for side = 0, 13 do
            local a, b = side * math.pi / 7, (side + 1) * math.pi / 7
            local low, up = rings[ring], rings[ring + 1]
            painted(builder, STONE, (side % 2 == 0 or ring == 4) and LIGHT or DARK, sky, { at(a, low[1] * radius, high + low[2]), at(b, low[1] * radius, high + low[2]),
                at(b, up[1] * radius, high + up[2]), at(a, up[1] * radius, high + up[2]) })
        end
    end
end

-- The beam over a row of columns: a plain course, FFA's little arches, and a moulding that stands out.
local function entablature(builder, work)
    local x0, x1, y, front, back = work.x, work.x1 + 1, work.y + work.high, work.z + 1, work.z - 0.1
    for x = x0, x1 - 1 do
        local light = builder:light(x + 0.5, y + 0.4, front + 0.4)
        plate(builder, STONE, BLACK, light, x, y, x + 1, y + 0.95, front)
        plate(builder, STONE, LIGHT, light, x, y + 0.04, x + 1, y + 0.26, front + LAYER)
        for arch = 0, 2 do
            local at = x + (arch + 0.5) / 3
            plate(builder, STONE, DARK, light, at - 0.13, y + 0.3, at + 0.13, y + 0.66, front + LAYER)
            plate(builder, STONE, LIGHT, light, at - 0.05, y + 0.3, at + 0.05, y + 0.54, front + LAYER * 2)
        end
        plate(builder, STONE, LIGHT, light, x, y + 0.72, x + 1, y + 0.92, front + 0.12)
        slab(builder, STONE, WHITE, light, x, x + 1, y + 0.95, front + 0.12, front - 0.12)
        slab(builder, STONE, DARK, light, x, x + 1, y + 0.94, front - 0.12, back)
        slab(builder, STONE, LIGHT, light, x, x + 1, y + 0.95, front - 0.3, back + 0.12)
        plate(builder, STONE, BLACK, light, x, y + 0.9, x + 1, y + 0.95, front + 0.13)
    end
end

-- A balustrade along a row of cells: a foot, turned balusters with light between them, a handrail; a pier at either end.
local function rail(builder, work)
    local x0, x1, y, high = work.x, work.x1 + 1, work.y, work.high
    local front = work.z + 1 - RAIL.back
    for x = x0, x1 - 1 do
        local light = builder:light(x + 0.5, y + high * 0.7, work.z + 1.2)
        block(builder, light, x, x + 1, y, y + RAIL.foot, front, front - RAIL.deep)
        plate(builder, STONE, BLACK, scaled(light, 0.9), x, y + RAIL.foot, x + 1, y + high - RAIL.cap, front - RAIL.deep + 0.02)
        for baluster = 0, 3 do
            local middle = x + (baluster + 0.5) / 4
            local tall = high - RAIL.cap - RAIL.foot
            local widths = { 0.07, 0.1, 0.085, 0.045, 0.07 }
            for part = 1, 4 do
                local y0, y1 = y + RAIL.foot + tall * (part - 1) / 4, y + RAIL.foot + tall * part / 4
                local a, b = widths[part], widths[part + 1]
                painted(builder, STONE, LIGHT, light, { { middle - a, y0, front - 0.08 }, { middle + a, y0, front - 0.08 }, { middle + b, y1, front - 0.08 }, { middle - b, y1, front - 0.08 } })
                painted(builder, STONE, WHITE, light, { { middle - a, y0, front - 0.07 }, { middle - a * 0.2, y0, front - 0.07 }, { middle - b * 0.2, y1, front - 0.07 }, { middle - b, y1, front - 0.07 } })
            end
        end
        block(builder, light, x, x + 1, y + high - RAIL.cap, y + high, front + 0.05, front - RAIL.deep - 0.03)
    end
    for _, x in ipairs({ x0, x1 - 0.3 }) do
        local light = builder:light(x + 0.15, y + high * 0.7, work.z + 1.2)
        block(builder, light, x, x + 0.3, y, y + high + 0.08, front + 0.08, front - RAIL.deep - 0.06)
    end
end

-- The southern edge of a raised floor: a kerb of dressed stones, and below it FFA's moulding with its little arches.
local function cornice(builder, work)
    local y, front = work.y, work.z + PROUD
    for x = work.x, work.x1 do
        local light = builder:light(x + 0.5, y + 0.3, front + 0.3)
        for half = 0, 1 do
            block(builder, scaled(light, 0.94 + 0.12 * chance(x + half / 2, work.z, 211)), x + half / 2, x + half / 2 + 0.5, y, y + work.high, front - 0.02, front - 0.42)
        end
        plate(builder, STONE, BLACK, light, x, y - 0.86, x + 1, y, front)
        plate(builder, STONE, WHITE, light, x, y - 0.12, x + 1, y - 0.02, front + 0.08)
        plate(builder, STONE, LIGHT, light, x, y - 0.24, x + 1, y - 0.14, front + 0.04)
        for arch = 0, 2 do
            local at = x + (arch + 0.5) / 3
            plate(builder, STONE, LIGHT, light, at - 0.14, y - 0.68, at + 0.14, y - 0.3, front + LAYER)
            plate(builder, STONE, DARK, light, at - 0.09, y - 0.68, at + 0.09, y - 0.38, front + LAYER * 2)
        end
        plate(builder, STONE, LIGHT, light, x, y - 0.82, x + 1, y - 0.72, front + 0.03)
    end
end

-- FFA's star, a disc of bronze let into the paving, in a raised ring. `size` is 1 where the paving round it is its own.
local function emblem(builder, work, size)
    size = type(size) == "number" and size or 1
    local x, z, y = work.x + 0.5, work.z + 0.5, work.y
    local light = builder:light(x, y + 0.1, z)
    local function ring(number, inner, outer, up)
        inner, outer = inner * size, outer * size
        for step = 0, 23 do
            local a, b = step * math.pi / 12, (step + 1) * math.pi / 12
            painted(builder, STAR, number, light, { { x + math.cos(a) * inner, y + up, z + math.sin(a) * inner }, { x + math.cos(b) * inner, y + up, z + math.sin(b) * inner },
                { x + math.cos(b) * outer, y + up, z + math.sin(b) * outer }, { x + math.cos(a) * outer, y + up, z + math.sin(a) * outer } })
        end
    end
    ring(BLACK, 0.5, 0.74, 0.004)
    ring(LIGHT, 0.55, 0.69, 0.02)
    ring(WHITE, 0.6, 0.63, 0.024)
    local points = {}
    for step = 0, 15 do
        local across, down = math.cos(step * math.pi / 8) * 0.56, math.sin(step * math.pi / 8) * 0.56
        points[#points + 1] = { x + across * size, y + 0.03, z + down * size, 0.5 + across * 0.87, 0.5 + down * 0.87 }
    end
    polygon(builder, STAR, light, points)
end

-- A wall that is an iron lattice from pier to pier, the dark behind it.
local function lattice(builder, work)
    local y, high, z = work.y, work.high, work.z + PROUD
    for x = work.x, work.x1 do
        local light = builder:light(x + 0.5, y + 1, z + 0.4)
        plate(builder, BARS, BLACK, { 0.35, 0.35, 0.45 }, x, y, x + 1, y + high, z - 0.02)
        for part = 0, math.ceil(high / 1.6) - 1 do
            local y0, y1 = y + part * 1.6, math.min(y + high, y + (part + 1) * 1.6)
            polygon(builder, BARS, light, { { x, y0, z, 0, 1 }, { x + 1, y0, z, 1, 1 }, { x + 1, y1, z, 1, 1 - (y1 - y0) / 1.6 }, { x, y1, z, 0, 1 - (y1 - y0) / 1.6 } })
        end
        block(builder, light, x, x + 1, y, y + 0.22, z + 0.12, z - 0.5)
        block(builder, light, x, x + 1, y + high - 0.2, y + high, z + 0.1, z - 0.6)
    end
end

-- A flat pier against a wall.
local function pilaster(builder, work)
    local x0, x1, y, z = work.x + 0.14, work.x1 + 0.86, work.y, work.z + 1.06
    local light = builder:light((x0 + x1) / 2, y + 1.2, z + 0.5)
    block(builder, light, x0 - 0.1, x1 + 0.1, y, y + 0.4, z + 0.26, z)
    plate(builder, STONE, BLACK, light, x0, y + 0.4, x1, y + work.high - 0.3, z + 0.16)
    plate(builder, STONE, LIGHT, light, x0 + 0.03, y + 0.42, x1 - 0.03, y + work.high - 0.32, z + 0.17)
    for _, at in ipairs({ 0.3, 0.7 }) do
        plate(builder, STONE, DARK, light, x0 + (x1 - x0) * at - 0.05, y + 0.6, x0 + (x1 - x0) * at + 0.05, y + work.high - 0.5, z + 0.18)
    end
    block(builder, light, x0 - 0.12, x1 + 0.12, y + work.high - 0.3, y + work.high, z + 0.3, z)
end

-- A tall opening into the dark, framed in dressed stone, with a step before it.
local function doorway(builder, work)
    local x0, x1, y, z, high = work.x, work.x1 + 1, work.y, work.z + PROUD, work.high
    local light = builder:light((x0 + x1) / 2, y + 1, z + 0.5)
    plate(builder, STONE, BLACK, { 0.45, 0.45, 0.55 }, x0, y, x1, y + high, z + 0.02)
    slab(builder, STONE, DARK, scaled(light, 0.55), x0, x1, y + 0.03, z + 0.05, z - 0.55)
    for _, side in ipairs({ { x0 - 0.3, x0 }, { x1, x1 + 0.3 } }) do
        for course = 0, 4 do
            block(builder, scaled(light, 0.95 + 0.08 * (course % 2)), side[1], side[2], y + course * high / 5, y + (course + 1) * high / 5, z + 0.16, z)
        end
    end
    block(builder, light, x0 - 0.42, x1 + 0.42, y + high, y + high + 0.42, z + 0.24, z)
    block(builder, light, (x0 + x1) / 2 - 0.2, (x0 + x1) / 2 + 0.2, y + high - 0.06, y + high + 0.54, z + 0.32, z, WHITE)
end

-- A cloth hanging down a wall, its foot cut to two points.
local function pennon(builder, work)
    local middle, top, foot, z = (work.x + work.x1 + 1) / 2, work.y + work.high, work.y + work.high * 0.38, work.z + PROUD
    local half = (work.x1 - work.x + 1) * 0.36
    local light = builder:light(middle, top - 0.8, z + 0.5)
    plate(builder, STONE, BLACK, light, middle - half - 0.12, top - 0.02, middle + half + 0.12, top + 0.08, z + 0.05)
    for layer, number in ipairs({ BLACK, LIGHT, DARK }) do
        local reach, lift = half + ({ 0.03, 0, -0.08 })[layer], z + layer * 0.01
        for side = -1, 1, 2 do
            painted(builder, CLOTH, number, light, { { middle, foot + 0.32, lift, 0.1 }, { middle + side * reach, foot, lift, 0.1 }, { middle + side * reach, top, lift, 0 }, { middle, top, lift, 0 } })
        end
    end
    -- The Mana tree's leaf.
    painted(builder, CLOTH, WHITE, light, { { middle, top - 1.35, z + 0.05 }, { middle + 0.15, top - 0.9, z + 0.05 }, { middle, top - 0.4, z + 0.05 }, { middle - 0.15, top - 0.9, z + 0.05 } })
end

-- A tall pointed window with its leading.
local function window(builder, work)
    local middle, y, z = (work.x + work.x1 + 1) / 2, work.y + 1.0, work.z + PROUD
    local half, high = 0.34, work.high - 1.3
    local light = builder:light(middle, y + 1, z + 0.5)
    local function arch(number, id, out, lift, lit)
        painted(builder, id, number, lit, { { middle - half - out, y - out, z + lift }, { middle + half + out, y - out, z + lift }, { middle + half + out, y + high, z + lift },
            { middle, y + high + 0.75 + out, z + lift }, { middle - half - out, y + high, z + lift } })
    end
    arch(BLACK, STONE, 0.15, 0, light)
    arch(WHITE, STONE, 0.12, LAYER, light)
    arch(BLACK, STONE, 0, LAYER * 2, light)
    for row = 0, math.floor(high / 0.3) do
        for side = 0, 1 do
            local x0 = middle - half + 0.03 + side * half
            plate(builder, CLOTH, (row + side) % 3 == 0 and WHITE or LIGHT, scaled(light, 1.1), x0, y + row * 0.3 + 0.03, x0 + half - 0.05, y + row * 0.3 + 0.27, z + LAYER * 3)
        end
    end
end

-- A step down out of a floor, seen from above: treads running into the dark.
local function stairhead(builder, work)
    local x0, x1, y, z = work.x, work.x1 + 1, work.y, work.z
    local light = builder:light((x0 + x1) / 2, y + 0.3, z + 1.3)
    slab(builder, STONE, BLACK, light, x0 + 0.04, x1 - 0.04, y + 0.006, z + 1, z)
    for step = 0, 4 do
        local near, dim = z + 0.06 + step * 0.19, 1 - step * 0.17
        slab(builder, STONE, step < 3 and LIGHT or DARK, scaled(light, dim), x0 + 0.1, x1 - 0.1, y + 0.012, near + 0.13, near)
    end
    for _, x in ipairs({ x0 - 0.06, x1 - 0.06 }) do block(builder, light, x, x + 0.12, y, y + 0.16, z + 1, z) end
end

-- Broad steps against the southern face of cells, going down `drop` over `runs` cells.
local function steps(builder, work)
    local count = math.max(2, math.floor(work.drop * 4 + 0.5))
    for step = 0, count - 1 do
        local y, front, back = work.y - step * work.drop / count, work.z + 1 + (step + 1) * work.runs / count, work.z + 1 + step * work.runs / count
        local light = builder:light((work.x + work.x1 + 1) / 2, y + 0.3, front + 0.2)
        slab(builder, STONE, LIGHT, light, work.x, work.x1 + 1, y, front, back)
        slab(builder, STONE, WHITE, light, work.x, work.x1 + 1, y + 0.002, front, front - 0.05)
        plate(builder, STONE, DARK, light, work.x, y - work.drop / count, work.x1 + 1, y, front)
        plate(builder, STONE, BLACK, light, work.x, y - work.drop / count, work.x1 + 1, y - work.drop / count + 0.03, front + 0.002)
    end
end

-- Marble: octagons with dark lozenges between them, no two slabs quite alike.
local function marble(builder, x, z, level)
    local cut, y = 0.16, level + 0.003
    local light = builder:light(x + 0.5, level, z + 0.5)
    local lit = scaled(light, 0.84 + 0.1 * chance(x, z, 201))
    local id = STONE
    slab(builder, id, DARK, light, x, x + 1, y, z + 1, z)
    painted(builder, id, chance(x, z, 202) > 0.86 and LIGHT or WHITE, lit, { { x + cut, y + 0.002, z + 0.02 }, { x + 1 - cut, y + 0.002, z + 0.02 }, { x + 0.98, y + 0.002, z + cut }, { x + 0.98, y + 0.002, z + 1 - cut },
        { x + 1 - cut, y + 0.002, z + 0.98 }, { x + cut, y + 0.002, z + 0.98 }, { x + 0.02, y + 0.002, z + 1 - cut }, { x + 0.02, y + 0.002, z + cut } })
    -- Veins.
    for vein = 0, 1 do
        local from, turn = chance(x, z, 203 + vein), chance(x, z, 205 + vein) - 0.5
        local a_x, a_z = x + 0.2 + 0.4 * from, z + 0.2 + 0.5 * vein
        if from > 0.55 then
            for part = 0, 2 do
                local x0, x1 = a_x - 0.12 + part * 0.13, a_x + 0.01 + part * 0.13
                local z0, z1 = a_z + turn * part * 0.24 + (part % 2) * 0.05, a_z + turn * (part + 1) * 0.24 + ((part + 1) % 2) * 0.05
                painted(builder, id, LIGHT, light, { { x0, y + 0.004, z0 }, { x1, y + 0.004, z1 }, { x1, y + 0.004, z1 + 0.035 }, { x0, y + 0.004, z0 + 0.035 } })
            end
        end
    end
end

-- A floor of dark and pale squares, polished: each holds a paler glint in its north-west.
local function chequer(builder, x, z, level)
    local dark = (x + z) % 2 == 1
    local light, y = builder:light(x + 0.5, level, z + 0.5), level + 0.003
    slab(builder, STONE, BLACK, light, x, x + 1, y, z + 1, z)
    slab(builder, STONE, dark and DARK or WHITE, light, x + 0.025, x + 0.975, y + 0.002, z + 0.975, z + 0.025)
    slab(builder, STONE, dark and LIGHT or LIGHT, scaled(light, dark and 0.8 or 1), x + 0.12, x + 0.88, y + 0.003, z + 0.17, z + 0.12)
    slab(builder, STONE, dark and LIGHT or LIGHT, scaled(light, dark and 0.8 or 1), x + 0.12, x + 0.17, y + 0.003, z + 0.88, z + 0.12)
end

-- Where a story shuts a stair with a piece of the hall's edge ($2f).
local function shut_edge(builder, at, vertices)
    local proxy = setmetatable({ solid = vertices }, { __index = builder })
    rail(proxy, { x = at.x, x1 = at.x, z = at.z, y = at.y, high = 0.85 })
end

-- The star that opens where a guardian fell: round as the others, and no wider than its one tile, which columns may stand beside.
local OPENED = 0.67
local function opened_star(builder, at, vertices)
    emblem(setmetatable({ solid = vertices }, { __index = builder }), at, OPENED)
end

StageTemple.block, StageTemple.plate, StageTemple.slab, StageTemple.STONE, StageTemple.BRICK = block, plate, slab, STONE, BRICK
StageTemple.MODELS = { pillar = pillar, entablature = entablature, rail = rail, cornice = cornice, emblem = emblem, lattice = lattice, pilaster = pilaster,
    doorway = doorway, pennon = pennon, window = window, stairhead = stairhead, steps = steps }
StageTemple.GROWTHS = { marble = marble, chequer = chequer }
StageTemple.CHANGED = { [0x2F] = shut_edge, [STAR] = opened_star }
StageTemple.HEIGHTS = {
    pillar = function(work, x, z)
        local radius = radius_of(work)
        return (x - work.x - radius) ^ 2 + (z - work.z - 1 + radius) ^ 2 < (radius * 0.85) ^ 2 and work.high or nil
    end,
    rail = function(work, _, z) return z > work.z + 0.35 and z < work.z + 0.72 and work.high or nil end,
}

return StageTemple
