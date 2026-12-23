-- A castle as the world map shows it: a brick front between two round towers, with battlements, a paved deck and
-- a tiled hall behind them, over an arched door or a gate with a portcullis. FFA draws only its front, cut off
-- by the rock above; the towers' roofs, the deck and the hall are designed here. It wears FFA's own brick pictures.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")
local StagePalace = require("love.render.stage_palace")

local StageCastle = {}

local BRICK, FOOT, ROUND_WEST, ROUND_EAST = 0x55, 0x54, 0x09, 0x0A
-- A picture that holds all four colours, for plainly coloured stone.
local INK = 0x1F
local PAVING, FRIEZE, BARS, DOOR = 0x58, 0x79, 0x1F, 0x2E
-- The roofs' tiles take the houses' class (`colour house $0d`).
local ROOF = 0x0D
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
-- One picture of bricks is this high, so that a course is as thick on screen as FFA draws it.
local COURSE = 1.6
local LAYER = 0.012
-- Battlements: how far apart, how wide, how high and how thick the merlons are, and how deep the deck lies behind them.
local MERLON = { pitch = 0.62, wide = 0.36, high = 0.5, thick = 0.26, deck = 0.35 }
-- Round openings and their stones are drawn this much taller than wide, against the camera's squash.
local TALL = Projection.UPRIGHT * 0.9
local DOORWAY = { half = 0.42, spring = 1.35, recess = 0.3, ring = 0.15, stones = 9 }
local GATE = { high = 2.7, frieze = 1.0, bars = 1.75, raised = 0.42 }
local TOWER = { rise = 1.15, corbel = 0.12, foot = 0.07, roof = 1.9, sides = 16, merlons = 12 }
local HALL = { high = 1.5, roof = 1.05, depth = 1.0 }

-- `bell=1`: the gable over the gate, and how far its banners hang. The bell takes the class of FFA's frieze over brick.
local BELFRY = { half = 0.95, high = 1.45, rise = 0.6, spring = 0.95, opening = 0.42, banner = 2.5 }
local BELL = 0x5A

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function slab(builder, id, number, light, x0, x1, y, front, back)
    painted(builder, id, number, light, { { x0, y, front }, { x1, y, front }, { x1, y, back }, { x0, y, back } })
end

-- The castle's solid height over its ground at a world point, nil beside it: what casts its shadow.
function StageCastle.height(castle, x, z)
    local radius = castle.towers / 2
    for _, middle in ipairs({ castle.x0 + radius, castle.x1 + 1 - radius }) do
        if (x - middle) ^ 2 + (z - castle.z - 2 + radius) ^ 2 < radius * radius then return castle.wall + TOWER.rise end
    end
    if z <= castle.z + 1 and z > castle.z + 1 - castle.depth then return castle.wall end
    return nil
end

-- How high its tallest pennant flies.
function StageCastle.top(castle)
    if castle.style == "palace" then return castle.wall + TOWER.rise + StagePalace.height(castle.towers / 2) + 0.5 end
    return castle.wall + TOWER.rise + TOWER.roof * castle.towers / 2 + 1
end

-- Bricks from (x0, y0) to (x1, y1) facing the camera, their courses counted from `ground`; with `foot`, the
-- lowest picture is the one that ends on the ground.
local function bricks(builder, x0, x1, y0, y1, z, ground, foot, shade)
    local x = x0
    while x < x1 - 1e-6 do
        local next_x = math.min(x1, math.floor(x * 4 + 1 + 1e-6) / 4)
        local y = y0
        while y < y1 - 1e-6 do
            local picture = math.floor((y - ground) / COURSE + 1e-6)
            local base = ground + picture * COURSE
            local next_y = math.min(y1, y < base + COURSE / 2 - 1e-6 and base + COURSE / 2 or base + COURSE)
            local light = builder:light((x + next_x) / 2, (y + next_y) / 2, z + 0.32)
            local u0, u1 = x - math.floor(x + 1e-6), next_x - math.floor(x + 1e-6)
            local v0, v1 = 1 - (next_y - base) / COURSE, 1 - (y - base) / COURSE
            polygon(builder, foot and picture == 0 and FOOT or BRICK, shade and scaled(light, shade) or light,
                { { x, y, z, u0, v1 }, { next_x, y, z, u1, v1 }, { next_x, next_y, z, u1, v0 }, { x, next_y, z, u0, v0 } })
            y = next_y
        end
        x = next_x
    end
end

-- A row of merlons along a wall's top, their fronts at `front`.
local function battlements(builder, x0, x1, y, front)
    local count = math.max(1, math.floor((x1 - x0 + MERLON.pitch - MERLON.wide) / MERLON.pitch))
    local pitch = count > 1 and (x1 - x0 - MERLON.wide) / (count - 1) or 0
    local light = builder:light((x0 + x1) / 2, y + MERLON.high, front + 0.3)
    slab(builder, INK, LIGHT, light, x0, x1, y, front, front - MERLON.thick)
    for index = 0, count - 1 do
        local left = x0 + index * pitch
        local right, top = left + MERLON.wide, y + MERLON.high
        plate(builder, INK, BLACK, light, left - 0.03, y, right + 0.03, top + 0.02, front)
        plate(builder, INK, LIGHT, light, left, y, right, top - 0.05, front + LAYER)
        plate(builder, INK, BLACK, light, left, y + MERLON.high * 0.42, right, y + MERLON.high * 0.5, front + LAYER * 2)
        slab(builder, INK, WHITE, light, left, right, top, front, front - MERLON.thick)
    end
end

-- A band of stone standing out below the battlements, on little corbels.
local function cornice(builder, x0, x1, y, z)
    local light = builder:light((x0 + x1) / 2, y - 0.2, z + 0.32)
    plate(builder, INK, BLACK, light, x0, y - 0.3, x1, y, z + 0.03)
    plate(builder, INK, LIGHT, light, x0, y - 0.14, x1, y - 0.02, z + 0.1)
    slab(builder, INK, WHITE, light, x0, x1, y - 0.02, z + 0.1, z)
    local corbels = math.floor((x1 - x0) * 4 + 0.5)
    for index = 0, corbels - 1 do
        local x = x0 + (index + 0.25) * (x1 - x0) / corbels
        plate(builder, INK, DARK, light, x, y - 0.28, x + 0.12, y - 0.14, z + 0.06)
    end
end

-- Roof tiles over a surface: `point(along, up)` gives its places for 0 to 1 each way.
local function tiles(builder, light, point, columns, courses, seed, roof)
    roof = roof or ROOF
    for course = 0, courses - 1 do
        local low, high = course / courses, (course + 1) / courses
        for column = 0, columns - 1 do
            local left, right = column / columns, (column + 1) / columns
            local a, b, c, d = point(left, low), point(right, low), point(right, high), point(left, high)
            local lit = scaled(light, 0.92 + 0.16 * chance(column + seed, course, 41))
            painted(builder, roof, chance(column + seed, course, 42) < 0.62 and LIGHT or DARK, lit, { a, b, c, d })
            -- A dark joint between two tiles, half a tile over from the course below.
            local joint = point(left + (course % 2) * 0.5 / columns, low)
            local over = point(left + (course % 2) * 0.5 / columns, high)
            painted(builder, roof, BLACK, light, { { joint[1] - 0.014, joint[2] + 0.004, joint[3] + 0.004 }, { joint[1] + 0.014, joint[2] + 0.004, joint[3] + 0.004 },
                { over[1] + 0.014, over[2] + 0.004, over[3] + 0.004 }, { over[1] - 0.014, over[2] + 0.004, over[3] + 0.004 } })
            -- Each course ends in a dark edge over the one below.
            local edge = 0.18
            local function up(from, to) return { from[1] + (to[1] - from[1]) * edge, from[2] + (to[2] - from[2]) * edge + 0.01,
                from[3] + (to[3] - from[3]) * edge + 0.006 } end
            painted(builder, roof, BLACK, light, { { a[1], a[2] + 0.01, a[3] + 0.006 }, { b[1], b[2] + 0.01, b[3] + 0.006 }, up(b, c), up(a, d) })
        end
    end
end

local function pennant(builder, x, y, z, roof)
    roof = roof or ROOF
    local light = builder:light(x, y + 1, z + 0.3)
    plate(builder, INK, BLACK, light, x - 0.025, y - 0.1, x + 0.025, y + 0.95, z)
    painted(builder, roof, BLACK, light, { { x, y + 0.42, z + 0.01, 0 }, { x + 0.78, y + 0.68, z + 0.01, 0.5 }, { x, y + 0.95, z + 0.01, 0 } })
    painted(builder, roof, LIGHT, light, { { x + 0.03, y + 0.49, z + 0.02, 0 }, { x + 0.68, y + 0.68, z + 0.02, 0.5 }, { x + 0.03, y + 0.88, z + 0.02, 0 } })
end

-- An arrow slit in a frame of pale stone.
local function slit(builder, light, x, y, z)
    plate(builder, INK, WHITE, light, x - 0.12, y - 0.08, x + 0.12, y + 0.7, z)
    plate(builder, INK, BLACK, light, x - 0.055, y, x + 0.055, y + 0.62, z + LAYER)
    plate(builder, INK, BLACK, light, x - 0.1, y + 0.26, x + 0.1, y + 0.38, z + LAYER)
end

-- A round tower standing one cell before the wall: FFA's two curved pictures round its front, a wider crown with
-- merlons all the way round, and a pointed roof inside them.
local function tower(builder, castle, middle)
    local radius, ground = castle.towers / 2, castle.area.level
    local z, shaft, top = castle.z + 2 - radius, radius * 0.97, castle.wall + TOWER.rise
    local function at(angle, out, y) return { middle - math.cos(angle) * out, ground + y, z + math.sin(angle) * out } end
    local sides = TOWER.sides
    for side = 0, sides - 1 do
        local a, b = side * math.pi / sides, (side + 1) * math.pi / sides
        local half = (a + b) / 2
        local along = math.cos(half) * (radius + 0.35)
        local lights = {}
        for step = 0, 2 do lights[step] = builder:light(middle - along, ground + 0.4 + step * top * 0.4, z + math.sin(half) * (radius + 0.35)) end
        local function u(angle)
            local across = 1 - math.cos(angle)
            return side < sides / 2 and across or across - 1
        end
        local id = side < sides / 2 and ROUND_WEST or ROUND_EAST
        local pictures = math.ceil(top / COURSE)
        for picture = 0, pictures - 1 do
            local y0, y1 = picture * COURSE, math.min(top, (picture + 1) * COURSE)
            local v0 = 1 - (y1 - y0) / COURSE
            local p, q, r, s = at(a, shaft, y0), at(b, shaft, y0), at(b, shaft, y1), at(a, shaft, y1)
            p[4], p[5], q[4], q[5], r[4], r[5], s[4], s[5] = u(a), 1, u(b), 1, u(b), v0, u(a), v0
            polygon(builder, id, lights[math.min(2, math.floor(picture * 3 / pictures))], { p, q, r, s })
        end
        local function band(number, light, low, high, out_low, out_high)
            painted(builder, INK, number, light, { at(a, out_low, low), at(b, out_low, low), at(b, out_high, high), at(a, out_high, high) })
        end
        band(DARK, lights[0], 0, 0.3, shaft + TOWER.foot, shaft + TOWER.foot)
        band(WHITE, lights[0], 0.3, 0.36, shaft + TOWER.foot, shaft)
        band(BLACK, lights[0], 0, 0.06, shaft + TOWER.foot + 0.01, shaft + TOWER.foot + 0.01)
        local crown = shaft + TOWER.corbel
        band(BLACK, lights[2], top - 0.34, top - 0.2, shaft + 0.01, crown)
        band(LIGHT, lights[2], top - 0.2, top, crown, crown)
        band(BLACK, lights[2], top - 0.05, top, crown + 0.01, crown + 0.01)
    end
    local crown = shaft + TOWER.corbel
    local sky = builder:light(middle, ground + top + 0.6, z)
    local disc = {}
    for step = 0, sides * 2 - 1 do disc[#disc + 1] = at(step * math.pi / sides, crown, top) end
    painted(builder, INK, LIGHT, sky, disc)
    for merlon = 0, TOWER.merlons - 1 do
        local turn = (merlon + 0.5) * 2 * math.pi / TOWER.merlons
        local a, b, high = turn - 0.16, turn + 0.16, top + MERLON.high
        -- The near ones show their outsides, the far ones their insides.
        local out = math.sin(turn) > 0 and crown or crown - MERLON.thick
        painted(builder, INK, BLACK, sky, { at(a - 0.03, out, top), at(b + 0.03, out, top), at(b + 0.03, out, high + 0.02), at(a - 0.03, out, high + 0.02) })
        local face = math.sin(turn) > 0 and crown + LAYER or crown - MERLON.thick + LAYER
        painted(builder, INK, LIGHT, sky, { at(a, face, top), at(b, face, top), at(b, face, high - 0.04), at(a, face, high - 0.04) })
        painted(builder, INK, WHITE, sky, { at(a, crown, high), at(b, crown, high), at(b, crown - MERLON.thick, high), at(a, crown - MERLON.thick, high) })
    end
    local eave, rise = crown - MERLON.thick - 0.08, TOWER.roof * radius
    if castle.style == "palace" then
        StagePalace.dome(builder, sky, middle, ground + top + 0.1, z, eave)
    elseif castle.style ~= "bare" then
        tiles(builder, sky, function(along, up)
            local out = eave * (1 - up) + 0.02
            return at(along * math.pi, out, top + 0.12 + rise * (up - 0.12 * math.sin(up * math.pi)))
        end, 10, 6, middle, castle.roof)
        pennant(builder, middle, ground + top + rise + 0.05, z, castle.roof)
    end
    for _, turn in ipairs({ 0.36, 0.62 }) do
        local x, front = middle - math.cos(turn * math.pi) * shaft, z + math.sin(turn * math.pi) * shaft
        slit(builder, builder:light(x, ground + castle.wall * 0.5, front + 0.35), x, ground + castle.wall * (turn < 0.5 and 0.62 or 0.36), front + 0.03)
    end
end

-- An arched door set back into the wall: FFA's round-topped door behind an arch of wedge stones, a step before it.
local function doorway(builder, castle, front, top)
    local ground, middle = castle.area.level, castle.door0 + 0.5
    local half, spring = DOORWAY.half, ground + DOORWAY.spring
    local crown = spring + half * TALL
    local light = builder:light(middle, ground + 0.9, front + 0.4)
    local left, right = castle.door0, castle.door0 + 1
    bricks(builder, left, middle - half, ground, spring, front, ground, true)
    bricks(builder, middle + half, right, ground, spring, front, ground, true)
    bricks(builder, left, right, crown, top, front, ground, false)
    local function arc(angle, out) return middle - math.cos(angle) * (half + out), spring + math.sin(angle) * (half + out) * TALL end
    local steps = DOORWAY.stones
    for step = 0, steps - 1 do
        local a, b = step * math.pi / steps, (step + 1) * math.pi / steps
        local ax, ay = arc(a, 0)
        local bx, by = arc(b, 0)
        -- The brick between the arch and the square round it.
        painted(builder, INK, LIGHT, light, { { ax, ay, front }, { bx, by, front }, { step + 1 > steps / 2 and right or bx, crown, front },
            { step < steps / 2 and left or ax, crown, front } })
        local cx, cy = arc(b - 0.03, DOORWAY.ring)
        local dx, dy = arc(a + 0.03, DOORWAY.ring)
        local ex, ey = arc(a + 0.03, 0.02)
        local fx, fy = arc(b - 0.03, 0.02)
        local ox, oy = arc(a, DOORWAY.ring + 0.03)
        local px, py = arc(b, DOORWAY.ring + 0.03)
        painted(builder, INK, BLACK, light, { { ax, ay, front + 0.04 }, { bx, by, front + 0.04 }, { px, py, front + 0.04 }, { ox, oy, front + 0.04 } })
        painted(builder, INK, step % 2 == 0 and WHITE or LIGHT, light, { { ex, ey, front + 0.06 }, { fx, fy, front + 0.06 }, { cx, cy, front + 0.06 }, { dx, dy, front + 0.06 } })
    end
    for _, side in ipairs({ -1, 1 }) do
        local inner, outer = middle + side * half, middle + side * (half + DOORWAY.ring)
        for stone = 0, 3 do
            local y0, y1 = ground + stone * DOORWAY.spring / 4, ground + (stone + 1) * DOORWAY.spring / 4
            local reach = outer + side * (stone % 2) * 0.07
            plate(builder, INK, BLACK, light, math.min(inner, reach) - 0.02, y0, math.max(inner, reach) + 0.02, y1, front + 0.04)
            plate(builder, INK, stone % 2 == 0 and WHITE or LIGHT, light, math.min(inner, reach), y0 + 0.04, math.max(inner, reach), y1 - 0.02, front + 0.06)
        end
    end
    local back = front - DOORWAY.recess
    plate(builder, INK, BLACK, light, middle - half, ground, middle + half, crown, back - 0.02)
    slab(builder, INK, DARK, scaled(light, 0.7), middle - half, middle + half, ground + 0.12, front, back)
    local leaf = builder.atlas.cutout_slots[DOOR]
    polygon(builder, leaf, scaled(light, 0.92), { { middle - 0.5, ground + 0.12, back, 0, 1 }, { middle + 0.5, ground + 0.12, back, 1, 1 },
        { middle + 0.5, crown + 0.06, back, 1, 0 }, { middle - 0.5, crown + 0.06, back, 0, 0 } })
    slab(builder, INK, WHITE, light, middle - 0.6, middle + 0.6, ground + 0.12, front + 0.42, front)
    plate(builder, INK, DARK, light, middle - 0.6, ground, middle + 0.6, ground + 0.12, front + 0.42)
end

-- A square gate as wide as its door cells: FFA's frieze over it, a dark passage one cell deep, and the portcullis
-- hanging in it, or down when shut.
local function gateway(builder, castle, front, top)
    local ground, x0, x1 = castle.area.level, castle.door0, castle.door1 + 1
    local crown = ground + GATE.high
    local light = builder:light((x0 + x1) / 2, ground + 1, front + 0.4)
    bricks(builder, x0, x1, crown + GATE.frieze, top, front, ground, false)
    plate(builder, INK, BLACK, light, x0, ground, x1, crown, front - 1)
    slab(builder, INK, DARK, scaled(light, 0.75), x0, x1, ground + 0.02, front, front - 0.45)
    slab(builder, INK, BLACK, light, x0, x1, ground + 0.02, front - 0.45, front - 1)
    local low = castle.gate == "shut" and ground or crown - GATE.high * GATE.raised
    for x = x0, x1 - 1 do
        polygon(builder, FRIEZE, light, { { x, crown, front + 0.07, 0, 1 }, { x + 1, crown, front + 0.07, 1, 1 },
            { x + 1, crown + GATE.frieze, front + 0.07, 1, 0.375 }, { x, crown + GATE.frieze, front + 0.07, 0, 0.375 } })
        local y = crown
        while y > low + 1e-6 do
            local next_y = math.max(low, y - GATE.bars)
            local v = (y - next_y) / GATE.bars
            polygon(builder, BARS, light, { { x, next_y, front - 0.12, 0, v }, { x + 1, next_y, front - 0.12, 1, v }, { x + 1, y, front - 0.12, 1, 0 },
                { x, y, front - 0.12, 0, 0 } })
            y = next_y
        end
        -- The bars end in points.
        for spike = 0, 3 do
            local at = x + (spike + 0.5) / 4
            painted(builder, INK, LIGHT, light, { { at - 0.07, low, front - 0.11 }, { at, low - 0.2, front - 0.11 }, { at + 0.07, low, front - 0.11 } })
        end
    end
    for _, side in ipairs({ { x0 - 0.16, x0 + 0.06 }, { x1 - 0.06, x1 + 0.16 } }) do
        plate(builder, INK, BLACK, light, side[1] - 0.03, ground, side[2] + 0.03, crown, front + 0.04)
        plate(builder, INK, WHITE, light, side[1], ground, side[2], crown, front + 0.07)
        for joint = 1, 4 do plate(builder, INK, DARK, light, side[1], ground + joint * 0.52, side[2], ground + joint * 0.52 + 0.05, front + 0.08) end
    end
end

-- The hall on the deck: a low brick house with a tiled roof along the castle.
local function hall(builder, castle, deck, back)
    local inner0, inner1 = castle.x0 + castle.towers, castle.x1 + 1 - castle.towers
    local x0, x1 = inner0 - 0.1, inner1 + 0.1
    local front, ground = back + HALL.depth, castle.area.level
    local eave = deck + HALL.high
    bricks(builder, x0, x1, deck, eave, front, ground, false)
    local light = builder:light((x0 + x1) / 2, deck + 0.9, front + 0.35)
    local windows = math.max(2, math.floor((x1 - x0) / 0.8))
    for window = 0, windows - 1 do
        slit(builder, light, x0 + (window + 0.5) * (x1 - x0) / windows, deck + 0.45, front + 0.02)
    end
    local left, right = x0 - 0.14, x1 + 0.14
    local roof = castle.style == "palace" and StagePalace.GLAZE or ROOF
    local sky = builder:light((x0 + x1) / 2, eave + HALL.roof + 1, front)
    plate(builder, roof, BLACK, sky, left, eave - 0.12, right, eave + 0.02, front + 0.16)
    tiles(builder, sky, function(along, up)
        return { left + (right - left) * along, eave + HALL.roof * up, front + 0.16 - (HALL.depth / 2 + 0.16) * up }
    end, math.floor((right - left) / 0.25 + 0.5), 5, castle.x0, roof)
    plate(builder, roof, WHITE, sky, left - 0.03, eave + HALL.roof - 0.02, right + 0.03, eave + HALL.roof + 0.07, front - HALL.depth / 2 + 0.02)
    if castle.style == "palace" then
        StagePalace.dome(builder, sky, (x0 + x1) / 2, eave + HALL.roof * 0.55, front - HALL.depth / 2 + 0.2, math.min(1.25, (x1 - x0) * 0.27))
    end
end

-- A banner on each side of a palace's gate, in the middle of the wall that is left there.
local function banners(builder, castle, front, top)
    for _, x in ipairs({ (castle.x0 + castle.towers + castle.door0) / 2, (castle.door1 + 1 + castle.x1 + 1 - castle.towers) / 2 }) do
        StagePalace.banner(builder, x, top - 0.75, castle.area.level + castle.wall * 0.3, front)
    end
end

-- A bell in an open gable over the gate, and a banner on the wall at either side of it: a town of faith, not a fortress.
local function belfry(builder, castle, front, top)
    local middle, half, foot = (castle.door0 + castle.door1 + 1) / 2, BELFRY.half, top + 0.02
    local z, light = front + 0.14, builder:light((castle.door0 + castle.door1 + 1) / 2, top + 1.2, front + 0.6)
    local spring, radius = foot + BELFRY.spring, BELFRY.opening
    local shoulder = foot + BELFRY.high
    plate(builder, INK, BLACK, light, middle - half - 0.05, foot, middle + half + 0.05, shoulder, z - 0.01)
    bricks(builder, middle - half, middle + half, foot, shoulder, z, foot, false)
    -- The gable's slopes, their coping, and a ball on the peak.
    local peak = shoulder + BELFRY.rise
    painted(builder, INK, LIGHT, light, { { middle - half, shoulder, z }, { middle + half, shoulder, z }, { middle, peak, z } })
    for _, side in ipairs({ -1, 1 }) do
        local out = middle + side * (half + 0.16)
        painted(builder, INK, BLACK, light, { { out, shoulder - 0.14, z + 0.03 }, { out, shoulder + 0.12, z + 0.03 }, { middle, peak + 0.24, z + 0.03 }, { middle, peak - 0.06, z + 0.03 } })
        painted(builder, ROOF, side < 0 and LIGHT or DARK, light, { { out, shoulder - 0.08, z + 0.05 }, { out, shoulder + 0.08, z + 0.05 }, { middle, peak + 0.19, z + 0.05 }, { middle, peak, z + 0.05 } })
        painted(builder, ROOF, LIGHT, light, { { out, shoulder + 0.08, z + 0.05 }, { middle, peak + 0.19, z + 0.05 }, { middle, peak + 0.19, z - 0.5 }, { out, shoulder + 0.08, z - 0.5 } })
    end
    -- The opening: a pale ring of stone round the dark, and the bell hanging in it from its yoke.
    local function arch(number, out, lift)
        local points = { { middle - radius - out, spring - 0.75 - out * 0.6, z + lift }, { middle + radius + out, spring - 0.75 - out * 0.6, z + lift } }
        for step = 0, 10 do
            local angle = step * math.pi / 10
            points[#points + 1] = { middle + math.cos(angle) * (radius + out), spring + math.sin(angle) * (radius + out) * TALL, z + lift }
        end
        painted(builder, INK, number, light, points)
    end
    arch(BLACK, 0.17, 0.02)
    arch(WHITE, 0.13, 0.03)
    arch(BLACK, 0, 0.04)
    plate(builder, INK, DARK, light, middle - radius, spring + 0.1, middle + radius, spring + 0.2, z + 0.05)
    local rings = { { 0.1, 0.12 }, { 0.17, -0.02 }, { 0.2, -0.28 }, { 0.3, -0.52 }, { 0.33, -0.6 } }
    for ring = 1, #rings - 1 do
        local a, b = rings[ring], rings[ring + 1]
        for band, edges in ipairs({ { -1, -0.35 }, { -0.35, 0.35 }, { 0.35, 1 } }) do
            painted(builder, BELL, ({ 1, 0, 2 })[band], light, { { middle + edges[1] * b[1], spring + b[2], z + 0.08 }, { middle + edges[2] * b[1], spring + b[2], z + 0.08 },
                { middle + edges[2] * a[1], spring + a[2], z + 0.08 }, { middle + edges[1] * a[1], spring + a[2], z + 0.08 } })
        end
    end
    plate(builder, BELL, BLACK, light, middle - 0.33, spring - 0.64, middle + 0.33, spring - 0.6, z + 0.09)
    plate(builder, BELL, LIGHT, light, middle - 0.06, spring - 0.74, middle + 0.06, spring - 0.64, z + 0.09)
end

local function banner(builder, middle, front, top)
    local light, half, foot = builder:light(middle, top - 1.4, front + 0.5), 0.36, top - BELFRY.banner
    local z = front + 0.06
    plate(builder, INK, BLACK, light, middle - half - 0.12, top - 0.06, middle + half + 0.12, top + 0.02, z + 0.05)
    for layer, number in ipairs({ BLACK, LIGHT, DARK }) do
        local inset = ({ 0.03, 0, -0.07 })[layer]
        local reach, lift = half + inset, z + layer * 0.01
        local points = { { middle - reach, foot - inset, lift, 0.1 }, { middle, foot + 0.3 - inset * 1.5, lift, 0.1 }, { middle, top - 0.06, lift, 0 }, { middle - reach, top - 0.06, lift, 0 } }
        painted(builder, ROOF, number, light, points)
        painted(builder, ROOF, number, light, { points[2], { middle + reach, foot - inset, lift, 0.1 }, { middle + reach, top - 0.06, lift, 0 }, points[3] })
    end
    -- The Mana tree's leaf.
    painted(builder, ROOF, WHITE, light, { { middle, top - 1.5, z + 0.05 }, { middle + 0.17, top - 1.0, z + 0.05 }, { middle, top - 0.45, z + 0.05 }, { middle - 0.17, top - 1.0, z + 0.05 } })
    painted(builder, ROOF, DARK, light, { { middle - 0.02, top - 1.6, z + 0.06 }, { middle + 0.02, top - 1.6, z + 0.06 }, { middle + 0.02, top - 0.7, z + 0.06 }, { middle - 0.02, top - 0.7, z + 0.06 } })
end

function StageCastle.castle(builder, castle)
    local ground, front = castle.area.level, castle.z + 1
    local top, back = ground + castle.wall, front - castle.depth
    local x0, x1 = castle.x0 + castle.towers, castle.x1 + 1 - castle.towers
    -- The wall runs a little into the towers.
    local wall0, wall1 = x0 - castle.towers / 2, x1 + castle.towers / 2
    bricks(builder, wall0, castle.door0, ground, top, front, ground, true)
    bricks(builder, castle.door1 + 1, wall1, ground, top, front, ground, true)
    if castle.gate then gateway(builder, castle, front, top) else doorway(builder, castle, front, top) end
    cornice(builder, x0 - 0.05, x1 + 0.05, top, front)
    battlements(builder, x0 + 0.06, x1 - 0.06, top, front + 0.1)
    if castle.bell then
        belfry(builder, castle, front, top)
        for _, side in ipairs({ { x0, castle.door0 }, { castle.door1 + 1, x1 } }) do banner(builder, (side[1] + side[2]) / 2, front, top - 0.45) end
    end
    local deck = top - MERLON.deck
    for x = castle.x0, castle.x1 do
        for z = back, front - 1 do
            for part = 0, 15 do
                local u, v = part % 4 / 4, math.floor(part / 4) / 4
                local light = builder:light(x + u + 0.125, top + 0.1, z + v + 0.125)
                polygon(builder, PAVING, light, { { x + u, deck, z + v + 0.25, u, v + 0.25 }, { x + u + 0.25, deck, z + v + 0.25, u + 0.25, v + 0.25 },
                    { x + u + 0.25, deck, z + v, u + 0.25, v }, { x + u, deck, z + v, u, v } })
            end
        end
    end
    -- The rear parapet, seen from inside.
    bricks(builder, castle.x0, castle.x1 + 1, deck, top, back + MERLON.thick, ground, false)
    battlements(builder, castle.x0, castle.x1 + 1, top, back + MERLON.thick)
    hall(builder, castle, deck, back + 0.55)
    if castle.style == "palace" then banners(builder, castle, front, top) end
    tower(builder, castle, castle.x0 + castle.towers / 2)
    tower(builder, castle, castle.x1 + 1 - castle.towers / 2)
end

-- The parts that love/render/stage_bastion.lua builds other strongholds of.
StageCastle.PARTS = { bricks = bricks, battlements = battlements, cornice = cornice, tiles = tiles, tower = tower, gateway = gateway, slit = slit,
    banner = banner, pennant = pennant }

return StageCastle
