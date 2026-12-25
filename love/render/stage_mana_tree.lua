-- The Mana Tree in other shapes than FFA's own (setting `mana_tree`; FFA's is love/render/stage_giants.lua). Both keep FFA's colours, light
-- in the west and dark in the east. "ancient" is FFA's bundle of pillars grown together into one thick old trunk: its flutes wind a little,
-- run out as buttress roots and open into the limbs of a high crown. "hanging" is slender and braided, with a wide flat crown on bare limbs,
-- strands with pale fruits hanging from its rim and green tendrils between its roots.
local StageModels = require("love.render.stage_models")

local StageManaTree = {}

local painted, chance = StageModels.painted, StageModels.chance
-- Pictures that hold all four colours of the bark and of the leaves; both are painted pixel by pixel.
local INK, LEAF = 0xC8, StageModels.PICTURES.bush
local FULL = { 1, 1, 1 }
-- Toward the afternoon sun, as the shade on a round thing is painted.
local SUN_X, SUN_Y, SUN_Z = -0.62, 0.7, 0.35

local function smooth(t) return t * t * (3 - 2 * t) end

-- A soft random field: lumps about one unit wide.
local function field(x, y, salt)
    local x0, y0 = math.floor(x), math.floor(y)
    local fx, fy = smooth(x - x0), smooth(y - y0)
    local low = chance(x0, y0, salt) * (1 - fx) + chance(x0 + 1, y0, salt) * fx
    local high = chance(x0, y0 + 1, salt) * (1 - fx) + chance(x0 + 1, y0 + 1, salt) * fx
    return low * (1 - fy) + high * fy
end

-- The bark's colour number: `tone` is 0 in full light and 3 in a furrow; its grain runs along the wood.
local function bark(tone, column, along, salt)
    local grain = chance(column, math.floor(along * 1.1 + chance(column, 1, salt) * 7), salt + 1) - 0.5
    return math.max(0, math.min(3, math.floor(tone + grain * 1.15 + 0.5)))
end

-- The buttresses round the trunk: { angle from the south toward the east, how far the root runs in trunk radii, how sharp, how it curls }.
local BUTTRESSES = {
    { -2.15, 1.35, 0.30, 0.2 }, { -1.5, 1.56, 0.25, -0.22 }, { -0.92, 1.42, 0.22, 0.26 }, { -0.42, 1.6, 0.21, -0.2 },
    { 0.1, 1.2, 0.2, 0.3 }, { 0.55, 1.62, 0.23, 0.22 }, { 1.12, 1.38, 0.24, -0.3 }, { 1.62, 1.55, 0.26, 0.2 }, { 2.2, 1.35, 0.3, -0.2 },
}
local FROM, TO = -2.3, 2.3

-- `waist` is how thick the trunk is in radii, `wind` how far its flutes turn on the way up, `forks` the part of its height where the limbs
-- begin, `thick` the limbs' size, `front` how far
-- the ones toward the camera come; `rings` are the crown's rings of leaves from the rim to the top: { count, how far out, how high }.
StageManaTree.SHAPES = {
    ancient = { tall = 1, front = 0.34, waist = 0.6, wind = 0.5, forks = 0.62, thick = 1.5, lift = 1.7, back = 0.42, flat = 0.78, moss = 0.8,
        rings = { { 17, 0.82, 0.62 }, { 13, 0.62, 0.78 }, { 8, 0.36, 0.9 }, { 3, 0.1, 0.96 } } },
    hanging = { tall = 1.2, front = 0.12, waist = 0.35, wind = 1.5, forks = 0.8, thick = 1, lift = 0.8, back = 0.5, flat = 0.5, moss = 0.9, strands = 76, tendrils = 110,
        rings = { { 26, 1.04, 0.32 }, { 18, 0.76, 0.42 }, { 12, 0.46, 0.48 }, { 5, 0.17, 0.5 } } },
}

-- How far the trunk's skin is from its middle, in radii, at an angle and a height; and how much of a flute's crest the place is.
local function skin(tree, angle, y, fork)
    local rise = y / fork
    local reach, crest = tree.shape.waist + 0.22 * math.exp(-rise * 4), 0
    local wind = tree.shape.wind * rise
    local out = 0
    for number, one in ipairs(BUTTRESSES) do
        local stand = 0.8 + 0.45 * chance(number, tree.salt, 401)
        local fade = math.exp(-y / (tree.radius * 0.42 * stand))
        local middle = one[1] + wind + one[4] * fade ^ 2 + 0.16 * (chance(number, tree.salt, 402) - 0.5)
        -- A root is narrower the farther out it is.
        local wide = one[3] * (1 - 0.45 * fade)
        local near = math.exp(-((angle - middle) / wide) ^ 2)
        crest = math.max(crest, near)
        out = math.max(out, near * (0.15 + (one[2] - 0.72) * fade))
    end
    -- The trunk closes over in a shoulder, which the limbs come out of.
    local shoulder = 1 - 0.72 * math.max(0, math.min(1, (rise - 0.62) / 0.38)) ^ 2
    return (reach + out) * shoulder + 0.035 * (field(angle * 5, y * 1.3, 403) - 0.5), crest
end

local function trunk(builder, tree, fork)
    local radius = tree.radius
    local columns = math.floor(74 * radius ^ 0.8)
    -- Rows lie close where the roots run out over the ground.
    local rows, y = { 0 }, 0
    while y < fork do
        y = math.min(fork, y + 0.05 + math.min(0.26, y * 0.24))
        rows[#rows + 1] = y
    end
    local rings = {}
    for row, height in ipairs(rows) do
        local ring = {}
        for column = 0, columns do
            local angle = FROM + (TO - FROM) * column / columns
            local reach, crest = skin(tree, angle, height, fork)
            ring[column] = { tree.x + math.sin(angle) * reach * radius, tree.y + height + 0.01, tree.z + math.cos(angle) * reach * radius * 0.96, crest, reach }
        end
        rings[row] = ring
    end
    for row = 1, #rows - 1 do
        local light
        for column = 0, columns - 1 do
            local a, b, c, d = rings[row][column], rings[row][column + 1], rings[row + 1][column + 1], rings[row + 1][column]
            if column % 8 == 0 then light = builder:light(a[1], a[2] + 0.2, a[3] + 0.2) end
            local angle, height = FROM + (TO - FROM) * (column + 0.5) / columns, rows[row]
            -- Which flank of a flute this is: the west ones are sunny.
            local flank = (d[4] - c[4]) * columns / 26
            local tone = (height < 0.35 and 2.2 or 2.75) - 2.5 * a[4] + 0.55 * math.sin(angle) + math.max(-0.7, math.min(0.8, flank))
            -- The grain winds with the flutes.
            local thread = math.floor(column - tree.shape.wind * height / fork * columns / (TO - FROM))
            local number, id = bark(tone, thread, height * 1.4 + a[5] * 2.2, 411), INK
            -- Moss lies on the roots' backs and climbs the wood here and there.
            local moss = field(angle * 3.4 + tree.salt, height * 0.75, 421) + 0.3 * math.exp(-height / (radius * 0.5)) - 0.18 * math.max(0, -math.sin(angle))
            if moss + 0.22 * (chance(thread, row, 423) - 0.5) > tree.shape.moss and a[4] > 0.25 then
                id, number = LEAF, math.max(0, math.min(3, number + (chance(thread, row, 424) > 0.6 and 1 or 0)))
            end
            painted(builder, id, number, light, { d, c, b, a })
        end
    end
    -- The hollow between the limbs.
    local top = {}
    for column = 0, columns, 6 do top[#top + 1] = rings[#rows][column] end
    painted(builder, INK, 2, FULL, top)
end

-- Round wood along a bent line of { x, y, z, radius }: limbs, twigs and the roots that run off through the grass.
local function wood(builder, line, salt, mossy)
    local sides, along = math.max(6, math.min(40, math.floor(line[math.min(#line, 10)][4] * 44))), 0
    local rims = {}
    for index, here in ipairs(line) do
        local before, after = line[math.max(1, index - 1)], line[math.min(#line, index + 1)]
        local dx, dy, dz = after[1] - before[1], after[2] - before[2], after[3] - before[3]
        local long = math.sqrt(dx * dx + dy * dy + dz * dz)
        dx, dy, dz = dx / long, dy / long, dz / long
        -- Two ways square to the wood; the first lies level.
        local flat = math.sqrt(dx * dx + dz * dz)
        local ax, az = 1, 0
        if flat > 0.05 then ax, az = dz / flat, -dx / flat end
        local bx, by, bz = -az * dy, az * dx - ax * dz, ax * dy
        local rim = {}
        for side = 0, sides do
            local turn = side * 2 * math.pi / sides
            local p, q = math.cos(turn), math.sin(turn)
            local nx, ny, nz = ax * p + bx * q, by * q, az * p + bz * q
            local knot = here[4] * (1 + 0.16 * (field(side * 6 / sides, index * 0.3, salt) - 0.5))
            rim[side] = { here[1] + nx * knot, here[2] + ny * knot, here[3] + nz * knot, nil, nil, nx * SUN_X + ny * SUN_Y + nz * SUN_Z, ny }
        end
        rims[index] = rim
    end
    for index = 1, #line - 1 do
        local light = builder:light(line[index][1], line[index][2] + 0.4, line[index][3] + 0.3)
        along = along + 1
        for side = 0, sides - 1 do
            local a, b, c, d = rims[index][side], rims[index][side + 1], rims[index + 1][side + 1], rims[index + 1][side]
            local number, id = bark(1.55 - 1.5 * a[6], side, along * 0.5, salt), INK
            if mossy and a[7] > 0.3 and field(index * 0.3, side * 8 / sides, salt + 3) > 0.62 then id = LEAF end
            painted(builder, id, number, light, { { a[1], a[2], a[3] }, { b[1], b[2], b[3] }, { c[1], c[2], c[3] }, { d[1], d[2], d[3] } })
        end
    end
end

-- A bent line from one place to another: it leaves along `lift` and wavers on its way.
local function bent(from, to, lift, thick, thin, parts, sway, salt)
    local line = {}
    local mx, my, mz = (from[1] + to[1]) / 2, from[2] + (to[2] - from[2]) * lift, (from[3] + to[3]) / 2
    for part = 0, parts do
        local t = part / parts
        local a, b, c = (1 - t) ^ 2, 2 * t * (1 - t), t * t
        local off = sway * math.sin(t * math.pi) * math.sin(t * 7 + salt)
        line[#line + 1] = { from[1] * a + mx * b + to[1] * c + off, from[2] * a + my * b + to[2] * c, from[3] * a + mz * b + to[3] * c + off * 0.6, thick + (thin - thick) * t ^ 0.8 }
    end
    return line
end

-- Thin roots that come out between the buttresses and dive into the grass again.
local function roots(builder, tree)
    for number, angle in ipairs({ -1.2, -0.7, -0.15, 0.32, 0.85, 1.35 }) do
        local radius, salt = tree.radius, number + tree.salt
        local far = 1.28 + 0.26 * chance(number, tree.salt, 431)
        local turn = angle + 0.5 * (chance(number, tree.salt, 432) - 0.5)
        local line, parts = {}, 14
        for part = 0, parts do
            local t = part / parts
            local out, way = radius * (0.4 + (far - 0.4) * t), angle + (turn - angle) * t + 0.09 * math.sin(t * 8 + salt)
            local thick = radius * 0.085 * (1 - t * 0.8)
            line[#line + 1] = { tree.x + math.sin(way) * out, tree.y + thick * (0.5 + 0.9 * math.sin(t * 9 + salt) * (1 - t)) - 0.04 * t, tree.z + math.cos(way) * out, thick }
        end
        wood(builder, line, 440 + number, true)
    end
end

-- One mass of leaves: a dark heart with leaves lying over it like shingles, sunny in the west and on top.
-- `flat` is how high it is for its width, `shade` how far it lies in the crown's own shade.
local function mass(builder, x, y, z, size, salt, flat, shade)
    local sides = 10
    local function heart(ring, step)
        local up = ({ -0.35, 0.1, 0.55, 0.85 })[ring]
        local angle = step * 2 * math.pi / sides
        local out = math.sqrt(1 - up * up) * size * 0.86
        return { x + math.cos(angle) * out, y + up * size * 0.9 * flat, z + math.sin(angle) * out, 0.1 }
    end
    for ring = 1, 3 do
        for step = 0, sides - 1 do
            local west = math.sin((step + 0.5) * 2 * math.pi / sides + 1.2) + ring * 0.3 - shade
            painted(builder, LEAF, west > 0.4 and 1 or west > -0.5 and 2 or 3, FULL, { heart(ring, step), heart(ring, step + 1), heart(ring + 1, step + 1), heart(ring + 1, step) })
        end
    end
    local count = math.floor(74 * size ^ 1.5)
    for leaf = 0, count - 1 do
        -- Evenly over the dome, from its hem to its top.
        local up = -0.42 + 1.4 * (leaf + 0.5) / count
        local angle = leaf * 2.39996 + salt
        local round_out = math.sqrt(math.max(0, 1 - up * up))
        local nx, nz = math.cos(angle) * round_out, math.sin(angle) * round_out
        -- The far side is never seen.
        if nz > -0.55 or up > 0.3 then
            local puff = size * (0.88 + 0.26 * chance(leaf, salt, 451))
            local px, py, pz = x + nx * puff, y + up * puff * flat, z + nz * puff
            -- It hangs outward and down.
            local down, out = -0.75 * round_out - 0.1, 0.35 + 0.65 * math.max(0, up)
            local round = angle + 0.9 * (chance(leaf, salt, 452) - 0.5)
            local dx, dz = math.cos(round) * out, math.sin(round) * out
            local long, wide = 0.3 + 0.14 * chance(leaf, salt, 453), 0.13 + 0.05 * chance(leaf, salt, 454)
            local sx, sz = -math.sin(round) * wide, math.cos(round) * wide
            local sun = nx * SUN_X + up * SUN_Y + nz * SUN_Z - shade + 0.6 * (chance(leaf, salt, 455) - 0.5)
            local number = sun > 0.62 and 0 or sun > 0.18 and 1 or sun > -0.3 and 2 or 3
            painted(builder, LEAF, number, FULL, { { px - dx * long * 0.5, py - down * long * 0.5, pz - dz * long * 0.5, 0.1 }, { px + sx, py + 0.03, pz + sz, 0.12 },
                { px + dx * long, py + down * long, pz + dz * long, 0.22 }, { px - sx, py + 0.03, pz - sz, 0.12 } })
        end
    end
end

-- Green tendrils that spring from between the roots, arch over and lie down in the grass.
local function tendrils(builder, tree)
    for number = 0, (tree.shape.tendrils or 0) - 1 do
        local angle = FROM + (TO - FROM) * (number + chance(number, 1, 491)) / tree.shape.tendrils
        local out = tree.radius * (0.85 + 0.4 * chance(number, 2, 491))
        local long, high = 0.55 + 0.75 * chance(number, 3, 491), 0.25 + 0.5 * chance(number, 4, 491)
        local way = angle + 0.9 * (chance(number, 5, 491) - 0.5)
        local x, z = tree.x + math.sin(angle) * out, tree.z + math.cos(angle) * out
        local side_x, side_z = math.cos(way) * 0.035, -math.sin(way) * 0.035
        local function at(t, side)
            local wide = (1 - t * 0.85) * side
            return { x + math.sin(way) * long * t + side_x * wide, tree.y + 0.05 + high * 4 * t * (1 - t) + 0.05 * (1 - t), z + math.cos(way) * long * t + side_z * wide, 0.1 * t }
        end
        local number_of = chance(number, 6, 491) > 0.6 and 0 or 1
        for part = 0, 4 do
            local a, b = part / 5, (part + 1) / 5
            painted(builder, LEAF, math.min(3, number_of + (part == 0 and 1 or 0)), FULL, { at(a, -1), at(a, 1), at(b, 1), at(b, -1) })
        end
    end
end

-- A strand that hangs from the crown's rim, with small leaves and pale round fruits; its end swings most.
local function strand(builder, x, y, z, long, salt)
    local parts = math.ceil(long / 0.45)
    local function at(part)
        local t = part / parts
        return x + 0.12 * math.sin(part * 0.8 + salt), y - long * t, z + 0.08 * math.cos(part * 0.7 + salt), 0.5 * t
    end
    for part = 0, parts - 1 do
        local ax, ay, az, sway = at(part)
        local bx, by, bz, below = at(part + 1)
        painted(builder, LEAF, 2, FULL, { { ax - 0.022, ay, az, sway }, { ax + 0.022, ay, az, sway }, { bx + 0.022, by, bz, below }, { bx - 0.022, by, bz, below } })
        local side, pick = part % 2 == 0 and 1 or -1, chance(part, salt, 501)
        if pick > 0.72 then
            local size, points = 0.075 + 0.03 * chance(part, salt, 502), {}
            for corner = 0, 7 do
                local turn = corner * math.pi / 4
                points[corner + 1] = { bx + side * 0.09 + math.cos(turn) * size, by + math.sin(turn) * size * 0.85, bz + 0.03 - math.sin(turn) * size * 0.5, below }
            end
            painted(builder, INK, 1, FULL, points)
            painted(builder, INK, 0, FULL, { { points[3][1] - size * 0.6, points[3][2] - size * 0.3, bz + 0.04, below }, { points[3][1] + size * 0.2, points[3][2] - size * 0.3, bz + 0.04, below },
                { points[3][1] + size * 0.2, points[3][2] - size * 1.1, bz + 0.06, below }, { points[3][1] - size * 0.6, points[3][2] - size * 1.1, bz + 0.06, below } })
        elseif pick > 0.2 then
            painted(builder, LEAF, pick > 0.5 and 0 or 1, FULL, { { bx, by + 0.05, bz, below }, { bx + side * 0.13, by + 0.03, bz + 0.03, below }, { bx + side * 0.2, by - 0.12, bz + 0.05, below }, { bx + side * 0.05, by - 0.06, bz + 0.02, below } })
        end
    end
end

-- The limbs: { angle from the south toward the east, how far out (false: the shape's `front`) and how high over the fork in crown widths, how thick in trunk radii }.
local LIMBS = {
    { -1.75, 0.84, 0.34, 0.26 }, { 1.7, 0.86, 0.32, 0.25 }, { -1.05, 0.7, 0.38, 0.22 }, { 1.0, 0.72, 0.36, 0.23 },
    { -0.5, false, 0.5, 0.22 }, { 0.55, false, 0.48, 0.21 }, { -2.5, 0.6, 0.46, 0.22 }, { 2.6, 0.62, 0.46, 0.22 },
}

local function crown(builder, tree, fork)
    local flat = tree.shape.flat
    local wide, radius, base = tree.crown, tree.radius, tree.y + fork
    -- The crown hangs back from the camera's side, so the trunk under it is seen.
    local back = tree.z - wide * tree.shape.back
    -- The crown is one round thing in the light, whatever its masses are.
    local function leaves_at(x, y, z, size, salt)
        local shade = 0.42 * (x - tree.x) / wide - 0.1 + 0.3 * math.max(0, (base + wide * 0.45 - y) / wide * 2)
        mass(builder, x, y, z, size, salt, flat, shade)
    end
    for number, limb in ipairs(LIMBS) do
        local sin, cos, far = math.sin(limb[1]), math.cos(limb[1]), wide * (limb[2] or tree.shape.front)
        local from = { tree.x + sin * radius * 0.4, base - radius * 1.25, tree.z + cos * radius * 0.38 }
        local to = { tree.x + sin * far, base + wide * limb[3] * tree.shape.lift, back + cos * far * 0.7 }
        local thick = radius * limb[4] * tree.shape.thick
        local line = bent(from, to, 0.75, thick, thick * 0.3, 32, radius * 0.16, number)
        -- It swells out of the trunk like a muscle.
        for part = 1, 8 do line[part][4] = line[part][4] * (0.45 + 0.55 * smooth((part - 1) / 8)) end
        wood(builder, line, 460 + number, true)
        -- Each limb ends in a hand of boughs, and each bough in leaves.
        for bough = -1, 1 do
            local turn, start = limb[1] + bough * 0.7, 0.62 + 0.12 * bough
            local at = { from[1] + (to[1] - from[1]) * start, from[2] + (to[2] - from[2]) * (start + 0.12), from[3] + (to[3] - from[3]) * start }
            local tip = { to[1] + math.sin(turn) * wide * 0.17, to[2] + wide * 0.05 * chance(number, bough, 471), to[3] + math.cos(turn) * wide * 0.12 }
            wood(builder, bent(at, tip, 0.6, thick * 0.42, thick * 0.12, 7, radius * 0.06, bough), 480 + number, false)
            leaves_at(tip[1], tip[2] + 0.2, tip[3], 1 + 0.4 * chance(number, bough, 472), number * 5 + bough)
        end
    end
    -- The dome over the limbs.
    for ring, leaves in ipairs(tree.shape.rings) do
        local count, far, up = leaves[1], leaves[2], leaves[3]
        for index = 0, count - 1 do
            local angle = (index + 0.6 * chance(index, ring, 473)) * 2 * math.pi / count + ring
            local out = wide * far * (0.94 + 0.12 * chance(index, ring, 476))
            leaves_at(tree.x + math.sin(angle) * out, base + wide * up + 0.4 * chance(index, ring, 474), back + math.cos(angle) * out * 0.72,
                1.15 + 0.5 * chance(index, ring, 475), index * 3 + ring)
        end
    end
    -- Few strands before the trunk, many beside it.
    local strands = tree.shape.strands or 0
    for number = 0, strands - 1 do
        local angle = -1.9 + 3.8 * (number + 0.7 * chance(number, 1, 505)) / strands
        local out = wide * (0.72 + 0.3 * chance(number, 2, 505))
        if math.abs(angle) > 0.3 or number % 3 == 0 then
            strand(builder, tree.x + math.sin(angle) * out, base + wide * tree.shape.rings[1][3], back + math.cos(angle) * out * 0.74, 3.2 + 5 * chance(number, 3, 505), number)
        end
    end
end

function StageManaTree.tree(builder, tree, shape)
    tree.salt, tree.shape = 7, shape
    local fork = tree.high * shape.tall * shape.forks
    trunk(builder, tree, fork)
    roots(builder, tree)
    tendrils(builder, tree)
    crown(builder, tree, fork)
end

return StageManaTree
