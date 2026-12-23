-- Living rock for the room kit (love/render/kit.lua): the body of a cave's walls in broken facets, their dark tops, the lit
-- brow round the room, the sides of a pit, and the ragged edges of what lies on a cave's floor. Every corner is placed by
-- its own place in the world, so that one cell's rock runs on into the next.
local Paint = require("love.render.kit_paint")
local StageModels = require("love.render.stage_models")

local Rock = {}

local LAYER, chance, scaled, polygon, facing = Paint.LAYER, Paint.chance, Paint.scaled, Paint.polygon, StageModels.facing
-- A facet's shade by how squarely it meets the light; `shades` runs from the brightest facet to the darkest.
local FACETS = { 1.06, 0.86, 0.66 }

local function facet(builder, role, shades, light, a, b, c)
    local bright, shade = facing(a, b, c), 4
    for index = #FACETS, 1, -1 do if bright > FACETS[index] then shade = index end end
    polygon(builder, role, shades[shade], light, { a, b, c })
end

-- One cell of a face that looks south. A broad one, a room's far wall, bulges in buttresses and is cut back in ledges.
function Rock.face(builder, role, x, low, high, z, lit, broad, shades)
    local across, rows = 3, math.max(1, math.floor((high - low) / 0.4 + 0.5))
    local tall = (high - low) / rows
    local function corner(column, row)
        local at = x * across + column
        local cx, cy = x + column / across, low + row * tall
        if row == 0 then return { cx, cy, z + 0.01 + (broad and 0.03 * chance(at, 0, 43) or 0) } end
        if row == rows then return { cx, cy, z + 0.03 } end
        local ledge = chance(math.floor(at / 5 + 0.7 * chance(row, 3, 44)), row, 45)
        local buttress = math.sin(at * 0.9 + chance(math.floor(at / 7), 1, 46) * 3)
        local out = broad and -0.13 + 0.16 * (ledge - 0.5) + 0.07 * buttress + 0.12 * (chance(at, row, 47) - 0.5) or -0.06 + 0.14 * (chance(at, row, 47) - 0.5)
        return { cx + 0.2 / across * (chance(at, row, 48) - 0.5) * 2, cy + tall * 0.5 * (chance(at, row, 49) - 0.5), z + out }
    end
    for row = 0, rows - 1 do
        for column = 0, across - 1 do
            local a, b, c, d = corner(column, row), corner(column + 1, row), corner(column + 1, row + 1), corner(column, row + 1)
            local seed = x * across + column
            local light = scaled(lit((a[1] + c[1]) / 2, (a[2] + c[2]) / 2), 0.94 + 0.14 * chance(seed, row, 50))
            if chance(seed, row, 51) > 0.5 then facet(builder, role, shades, light, a, b, c); facet(builder, role, shades, light, a, c, d)
            else facet(builder, role, shades, light, a, b, d); facet(builder, role, shades, light, b, c, d) end
            -- A ledge that stands out over the rock below it has a worn, lit edge.
            local below_a, below_b = corner(column, row - 1), corner(column + 1, row - 1)
            if broad and row > 0 and a[3] > below_a[3] + 0.05 and b[3] > below_b[3] + 0.02 then
                polygon(builder, role, shades[1], scaled(light, 1.05), { { a[1], a[2] - 0.01, a[3] + LAYER }, { b[1], b[2] - 0.01, b[3] + LAYER },
                    { b[1], b[2] + 0.02 + 0.05 * chance(seed + 1, row, 52), b[3] + LAYER }, { a[1], a[2] + 0.02 + 0.05 * chance(seed, row, 52), a[3] + LAYER } })
            end
        end
    end
end

-- The dark top of a wall cell: `y(down)` is its height at a row of the cell, `lift(x, z)` how far the rock may rise there.
local PART = 2
function Rock.top(builder, role, x, z, y, level)
    local function corner(column, row)
        local at_x, at_z = x * PART + column, z * PART + row
        local cx, cz = column / PART, row / PART
        local free = level(cx, cz)
        local up = free and 0.2 * chance(at_x, at_z, 77) or 0
        if free and column % PART ~= 0 then cx = cx + 0.24 * (chance(at_x, at_z, 78) - 0.5) end
        if free and row % PART ~= 0 then cz = cz + 0.24 * (chance(at_x, at_z, 79) - 0.5) end
        return { x + cx, y(cz) + up, z + cz }
    end
    for row = 0, PART - 1 do
        for column = 0, PART - 1 do
            local a, b, c, d = corner(column, row + 1), corner(column + 1, row + 1), corner(column + 1, row), corner(column, row)
            local seed_x, seed_z = x * PART + column, z * PART + row
            local bright = 0.3 + 0.08 * chance(seed_x, seed_z, 76)
            local light = { bright, bright * 0.95, bright * 1.04 }
            polygon(builder, role, 2, light, { a, b, c }); polygon(builder, role, 2, scaled(light, 0.93), { a, c, d })
        end
    end
end

-- The brow along one side of a cell: jagged, lit, hanging a little over the room. `at(along, out)` places a point, `out`
-- being towards the room; `first` is the side's place in the world, for its run into the next cell.
function Rock.brow(builder, role, light, first, salt, at, wide)
    local parts = 4
    local function edge(part) return 0.01 + 0.09 * chance(first * parts + part, salt, 81) end
    local function back(part) return wide * (0.55 + 0.75 * chance(first * parts + part, salt, 82)) end
    for part = 0, parts - 1 do
        local a, b, a_out, b_out, a_in, b_in = part / parts, (part + 1) / parts, edge(part), edge(part + 1), back(part), back(part + 1)
        local lit = scaled(light, 0.86 + 0.22 * chance(first * parts + part, salt, 83))
        polygon(builder, role, 2, lit, { at(a, a_out, 1), at(b, b_out, 1), at(b, -b_in, 1), at(a, -a_in, 1) })
        polygon(builder, role, 1, lit, { at(a, a_out - 0.015, 2), at(b, b_out - 0.015, 2), at(b, -b_in * 0.45, 2), at(a, -a_in * 0.35, 2) })
        if chance(first * parts + part, salt, 84) > 0.6 then
            polygon(builder, role, 0, lit, { at(a + 0.02, a_out - 0.03, 3), at(b - 0.05, b_out - 0.03, 3), at(b - 0.08, -0.01, 3) })
        end
    end
end

-- The side of a pit: rock going down from the floor to `depth` where `inward(u, v)` is 1, 0 being the pit's rim.
function Rock.side(builder, role, x, z, depth, inward, shades)
    local parts = 4
    local function corner(column, row)
        local u, v = column / parts, row / parts
        local down = inward(u, v)
        local at_x, at_z = x * parts + column, z * parts + row
        local y = down < 0.2 and 0.05 or -(down - 0.25) / 0.75 * depth
        if down > 0.2 and down < 0.99 then y = y - depth * 0.24 * (chance(at_x, at_z, 85) - 0.5) end
        return { x + u, y, z + v, down }
    end
    for row = 0, parts - 1 do
        for column = 0, parts - 1 do
            local a, b, c, d = corner(column, row + 1), corner(column + 1, row + 1), corner(column + 1, row), corner(column, row)
            local down = (a[4] + b[4] + c[4] + d[4]) / 4
            for _, point in ipairs({ a, b, c, d }) do point[4] = nil end
            local light = scaled(builder:light(x + 0.5, 0, z + 0.5), (0.9 + 0.2 * chance(x * parts + column, z * parts + row, 86)) * math.max(0.12, 1.05 - down * depth * 0.75))
            facet(builder, role, shades, light, a, b, c); facet(builder, role, shades, light, a, c, d)
        end
    end
end

local SIDES = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
-- The outline of a cell of something that lies on the floor, drawn in raggedly on every side `joins(dx, dz)` says it ends:
-- a fan about the cell's middle, `in_by` further in.
function Rock.patch(x, z, y, joins, in_by)
    local parts, points = 4, { { x + 0.5, y, z + 0.5 } }
    local ends = {}
    for index, side in ipairs(SIDES) do ends[index] = not joins(side[1], side[2]) end
    local south, east, north, west = ends[1], ends[2], ends[3], ends[4]
    local function place(u, v)
        local seed_x, seed_z = math.floor((x + u) * parts + 0.5), math.floor((z + v) * parts + 0.5)
        local cut = 0.02 + 0.2 * chance(seed_x, seed_z, 87) + (in_by or 0)
        local px, pz = u, v
        if v == 1 and south then pz = 1 - cut elseif v == 0 and north then pz = cut end
        if u == 1 and east then px = 1 - cut elseif u == 0 and west then px = cut end
        points[#points + 1] = { x + px, y, z + pz }
    end
    for part = 0, parts - 1 do place(part / parts, 1) end
    for part = 0, parts - 1 do place(1, 1 - part / parts) end
    for part = 0, parts - 1 do place(1 - part / parts, 0) end
    for part = 0, parts - 1 do place(0, part / parts) end
    points[#points + 1] = { points[2][1], points[2][2], points[2][3] }
    return points
end

-- Draws such an outline piece by piece, each in the light of its own place, so that a lamp's glow runs over it evenly.
function Rock.lay(builder, role, shade, bright, points)
    local middle = points[1]
    for index = 2, #points - 1 do
        local a, b = points[index], points[index + 1]
        polygon(builder, role, shade, scaled(builder:light((middle[1] + a[1] + b[1]) / 3, middle[2], (middle[3] + a[3] + b[3]) / 3), bright), { middle, a, b })
    end
end

-- Crumbs of the floor's edge hanging over something sunk in it, on every side where it ends.
function Rock.crumbs(builder, x, z, joins)
    local light = builder:light(x + 0.5, 0, z + 0.5)
    for index, side in ipairs(SIDES) do
        if not joins(side[1], side[2]) then
            for part = 0, 3 do
                local along, across = side[1] == 0 and x or z, side[1] == 0 and z or x
                local function out(step) return 0.02 + 0.13 * chance(along * 4 + step, across, 88 + index) end
                local function at(run, inward, lift)
                    if side[1] == 0 then return { x + run, lift, side[2] > 0 and z + 1 - inward or z + inward } end
                    return { side[1] > 0 and x + 1 - inward or x + inward, lift, z + run }
                end
                local a, b = part / 4, (part + 1) / 4
                polygon(builder, "earth", 3, light, { at(a, 0, LAYER), at(b, 0, LAYER), at(b, out(part + 1) + 0.035, LAYER), at(a, out(part) + 0.035, LAYER) })
                polygon(builder, "earth", 1, scaled(light, 0.92), { at(a, -0.03, LAYER * 2), at(b, -0.03, LAYER * 2), at(b, out(part + 1), LAYER * 2), at(a, out(part), LAYER * 2) })
            end
        end
    end
end

return Rock
