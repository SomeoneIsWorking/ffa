-- The giant trees: the Mana Tree with its crown, the ancient broken trunks of its wood, and a fallen trunk that is a bridge.
-- FFA draws a trunk as a bundle of pillars, light in the west and dark in the east, black between them, and every pillar bends at its
-- foot into a long root.
local StageModels = require("love.render.stage_models")

local StageGiants = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
-- FFA's bark on the map's own pictures, from the sunny side round to the shade; one that holds all four colours; the crown's leaves.
local BARK, INK, LEAF = { 0xC6, 0xC6, 0xC7, 0xC8, 0xC8, 0xC9, 0xC9 }, 0xC8, StageModels.PICTURES.bush
local SIDES, COURSE = 28, 1
local HEART = { 0.4, 0.38, 0.4 }

-- How far the bark stands out round the trunk: long ridges that grow into the roots.
local function ridge(angle, turn) return 0.06 * math.cos(angle * 7 + turn) + 0.035 * math.cos(angle * 13 - turn * 2) end

-- An ancient trunk, broken off and hollow.
local function trunk(builder, tree)
    local turn, radius, high = tree.turn or tree.x, tree.radius, tree.high
    local function rim(step) return high - (0.35 + 1.5 * chance(step % (2 * SIDES), tree.x, 351)) * math.min(1, radius / 1.5) end
    local function at(step, y)
        local angle = step * math.pi / SIDES
        local flare = 1 + 0.42 * math.exp(-y / (0.5 * radius))
        local out = radius * flare * (1 + ridge(angle, turn) * (1 + 1.6 * math.exp(-y / radius)))
        return { tree.x - math.cos(angle) * out, tree.y + y, tree.z + math.sin(angle) * out * 0.92 }
    end
    local courses = math.ceil(high / COURSE)
    for step = 0, SIDES - 1 do
        local id = BARK[math.floor(step / SIDES * #BARK) + 1]
        local u0 = (step % 4) / 4
        for course = 0, courses - 1 do
            local y0, y1 = course * COURSE, (course + 1) * COURSE
            local a, b = math.min(y1, rim(step)), math.min(y1, rim(step + 1))
            if a > y0 or b > y0 then
                local p, q, r, s = at(step, y0), at(step + 1, y0), at(step + 1, math.max(y0, b)), at(step, math.max(y0, a))
                local light = builder:light(p[1] + (step < SIDES / 2 and -0.3 or 0.3), tree.y + y0 + 0.4, p[3] + 0.4)
                p[4], p[5], q[4], q[5], r[4], r[5], s[4], s[5] = u0, 1, u0 + 0.25, 1, u0 + 0.25, 0, u0, 0
                polygon(builder, id, light, { p, q, r, s })
            end
        end
    end
    -- Dark furrows run down the bark.
    for furrow = 0, 6 do
        local step = (furrow + 0.35 + 0.5 * chance(furrow, tree.x, 352)) * SIDES / 7
        local from, to = 0.2 + chance(furrow, tree.z, 353), high * (0.45 + 0.4 * chance(furrow, tree.x, 354))
        for part = 0, 5 do
            local y0, y1 = from + (to - from) * part / 6, from + (to - from) * (part + 1) / 6
            local wide = 0.55 * math.sin((part + 0.5) / 6 * math.pi)
            local p, q, r, s = at(step - wide, y0), at(step + wide, y0), at(step + wide, y1), at(step - wide, y1)
            for _, corner in ipairs({ p, q, r, s }) do corner[3] = corner[3] + 0.02 end
            painted(builder, INK, 3, builder:light(p[1], p[2], p[3] + 0.4), { p, q, r, s })
        end
    end
    -- The hollow heart of a broken trunk: the inner side of its far wall, dark, with a pale splintered rim.
    local floor = {}
    for step = 0, 2 * SIDES - 1 do
        local angle = step * math.pi / SIDES
        floor[#floor + 1] = { tree.x + math.cos(angle) * radius * 0.97, tree.y + high * 0.42, tree.z - math.sin(angle) * radius * 0.9 }
    end
    painted(builder, INK, 3, { 0.55, 0.5, 0.5 }, floor)
    for step = 0, SIDES - 1 do
        local function far(index, y, inset)
            local angle = index * math.pi / SIDES
            return { tree.x - math.cos(angle) * radius * inset, tree.y + y, tree.z - math.sin(angle) * radius * 0.92 * inset }
        end
        local a, b = rim(step + SIDES), rim(step + SIDES + 1)
        painted(builder, INK, 3, HEART, { far(step, high * 0.3, 0.86), far(step + 1, high * 0.3, 0.86), far(step + 1, b, 0.9), far(step, a, 0.9) })
        painted(builder, INK, 0, builder:light(tree.x, tree.y + high, tree.z), { far(step, a - 0.12, 0.9), far(step + 1, b - 0.12, 0.9), far(step + 1, b, 1), far(step, a, 1) })
        local p, q = at(step, rim(step)), at(step + 1, rim(step + 1))
        local function inner(point, drop) return { tree.x + (point[1] - tree.x) * 0.86, point[2] - drop, tree.z + (point[3] - tree.z) * 0.86 } end
        painted(builder, INK, step % 3 == 0 and 1 or 0, builder:light(p[1], p[2], p[3]), { p, q, inner(q, 0.05), inner(p, 0.05) })
    end
end

-- FFA's pictures of one pillar from its sunny edge to its dark one: the picture and the part of its width that is the pillar.
local LIT, PALE, DUSK, SHADE = { 0xC6, 0.02, 0.98 }, { 0xC7, 0.02, 0.98 }, { 0xC8, 0.02, 0.8 }, { 0xB9, 0.17, 0.82 }

-- One pillar and its root in one sweep: down the trunk from `top`, round the bend and out over the ground to `tip`.
-- `pillar` is { x, z, radius, tip x, tip z, picture }, all from the middle of the tree.
local function pillar(builder, tree, top, spec)
    local x, z, radius, tip_x, tip_z, picture = spec[1], spec[2], spec[3], spec[4], spec[5], spec[6]
    local far = math.sqrt((tip_x - x) ^ 2 + (tip_z - z) ^ 2)
    local out_x, out_z = (tip_x - x) / far, (tip_z - z) / far
    local bend = math.min(top, 0.5 + far * 0.75)
    -- The spine: straight down to the bend, then a curve that lies down as it goes out.
    local spine, straight, curve = {}, math.max(1, math.ceil(top - bend)), 10
    for part = 0, straight - 1 do spine[#spine + 1] = { 0, top - (top - bend) * part / straight, radius } end
    for part = 0, curve do
        local t = part / curve
        spine[#spine + 1] = { far * (0.12 * 2 * t * (1 - t) + t * t), bend * (1 - t) ^ 2 + radius * 0.3 * 2 * t * (1 - t), radius * (1 + 0.12 * math.sin(t * math.pi)) * (1 - t ^ 2.2) + 0.03 }
    end
    local sides, along = 8, 0
    local function at(index, side)
        local here, before, after = spine[index], spine[math.max(1, index - 1)], spine[math.min(#spine, index + 1)]
        local run, fall = after[1] - before[1], after[2] - before[2]
        local length = math.sqrt(run * run + fall * fall)
        run, fall = run / length, fall / length
        local turn = side * math.pi / sides
        local across, up = -math.cos(turn) * here[3], math.sin(turn) * here[3]
        -- Across is to the side of the way out; up is away from the wood behind.
        local forth = here[1] - fall * up
        return { tree.x + x + out_x * forth + out_z * across, tree.y + math.max(0.01, here[2] + run * up), tree.z + z + out_z * forth - out_x * across }
    end
    -- The sunny edge of the picture goes west.
    local west = out_z >= 0
    for index = 1, #spine - 1 do
        local step = math.sqrt((spine[index + 1][1] - spine[index][1]) ^ 2 + (spine[index + 1][2] - spine[index][2]) ^ 2)
        local v0 = along % 1
        local v1 = math.min(1, v0 + step)
        along = v0 + step >= 1 and 0 or along + step
        for side = 0, sides - 1 do
            local corners = { at(index, side), at(index, side + 1), at(index + 1, side + 1), at(index + 1, side) }
            for number, corner in ipairs(corners) do
                local share = (1 - math.cos((side + ((number == 2 or number == 3) and 1 or 0)) * math.pi / sides)) / 2
                corner[4] = picture[2] + (picture[3] - picture[2]) * (west and share or 1 - share)
                corner[5] = number <= 2 and v0 or v1
            end
            local p = corners[1]
            polygon(builder, picture[1], builder:light(p[1] + out_x * 0.4, p[2] + 0.2, p[3] + out_z * 0.4), corners)
        end
    end
end

-- The roots of a broken trunk: all but the far side, which is never seen.
local function roots(builder, tree)
    local count = math.floor(5 + tree.radius)
    for index = 0, count - 1 do
        local angle = math.pi + 0.3 - (math.pi + 0.6) * (index + 0.2 * (chance(index, tree.x, 361) - 0.5)) / (count - 1)
        local reach = tree.radius * (1.65 + 0.35 * chance(index, tree.z, 362))
        local side = math.cos(angle)
        pillar(builder, tree, tree.radius * 1.3, { side * tree.radius * 0.92, math.sin(angle) * tree.radius * 0.8, tree.radius * 0.36, math.cos(angle) * reach,
            math.sin(angle) * reach * 0.9, side < -0.3 and LIT or side < 0.35 and PALE or SHADE })
    end
end

-- The Mana Tree's trunk as FFA draws it in room (5,0): its broad pale middle that ends in two roots, and three pillars to each side.
-- Lengths are in trunk radii.
local PILLARS = {
    { -1.02, -0.2, 0.2, -1.62, 0.1, LIT }, { -0.84, 0.16, 0.24, -1.6, 0.62, LIT }, { -0.6, 0.42, 0.29, -1.2, 1.22, LIT },
    { 1.02, -0.2, 0.2, 1.62, 0.1, SHADE }, { 0.84, 0.16, 0.24, 1.6, 0.62, SHADE }, { 0.6, 0.42, 0.29, 1.2, 1.22, SHADE },
    { -0.2, 0.5, 0.36, -0.72, 1.52, PALE }, { 0.2, 0.5, 0.36, 0.72, 1.52, DUSK },
}

local function great_trunk(builder, tree)
    local radius = tree.radius
    -- What shows between the pillars is black.
    local core = {}
    for step = 0, 12 do
        local angle = math.pi + 0.3 - (math.pi + 0.6) * step / 12
        core[step] = { tree.x + math.cos(angle) * radius * 0.98, tree.z + math.sin(angle) * radius * 0.62 }
    end
    for step = 0, 11 do
        local a, b = core[step], core[step + 1]
        painted(builder, INK, 3, { 1, 1, 1 }, { { a[1], tree.y, a[2] }, { b[1], tree.y, b[2] }, { b[1], tree.y + tree.high, b[2] }, { a[1], tree.y + tree.high, a[2] } })
    end
    for _, one in ipairs(PILLARS) do
        pillar(builder, tree, tree.high, { one[1] * radius, one[2] * radius, one[3] * radius, one[4] * radius, one[5] * radius, one[6] })
    end
end

-- One mass of leaves in the crown, its near side broken by leaf tips.
local function clump(builder, x, y, z, size, salt)
    local dark, sunny = LEAF, builder.atlas.light_slots[LEAF]
    local rings = { { 0.62, -0.42 }, { 0.95, -0.12 }, { 1, 0.2 }, { 0.78, 0.55 }, { 0.42, 0.78 }, { 0, 0.86 } }
    local sides, full = 14, { 1, 1, 1 }
    local function at(ring, step)
        local angle = step * 2 * math.pi / sides + salt
        local out = rings[ring][1] * size * ((step % sides) % 2 == 0 and 1.07 or 0.93)
        return { x + math.cos(angle) * out, y + rings[ring][2] * size * 0.8, z + math.sin(angle) * out * 0.9, (step % 4) / 4, (ring % 2) / 2, 0.12 }
    end
    for step = 0, sides - 1 do
        local angle = (step + 0.5) * 2 * math.pi / sides + salt
        for ring = 1, #rings - 1 do
            local lit = -math.cos(angle) * 0.6 + rings[ring][2] * 0.9
            local p, q, r, s = at(ring, step), at(ring, step + 1), at(ring + 1, step + 1), at(ring + 1, step)
            p[4], q[4], r[4], s[4] = (step % 4) / 4, (step % 4 + 1) / 4, (step % 4 + 1) / 4, (step % 4) / 4
            p[5], q[5], r[5], s[5] = (ring % 2 + 1) / 2, (ring % 2 + 1) / 2, ring % 2 / 2, ring % 2 / 2
            polygon(builder, lit > 0.22 and sunny or dark, scaled(full, lit < -0.35 and 0.72 or 0.95), { p, q, r, s })
        end
        -- Leaf tips break the outline of every mass.
        for ring = 1, 4 do
            local p, q = at(ring, step), at(ring, step + 1)
            local out_x, out_z = math.cos(angle) * 0.3, math.sin(angle) * 0.26
            local lit = -math.cos(angle) * 0.6 + rings[ring][2] * 0.9
            if out_z > -0.1 then
                painted(builder, LEAF, lit > 0.45 and 0 or lit > -0.05 and 1 or 2, full, { { p[1], p[2], p[3] + 0.01, 0.12 }, { q[1], q[2], q[3] + 0.01, 0.12 },
                    { (p[1] + q[1]) / 2 + out_x, (p[2] + q[2]) / 2 - 0.22, (p[3] + q[3]) / 2 + out_z, 0.25 } })
            end
        end
    end
end

local function crown(builder, tree)
    local wide, high = tree.crown, tree.y + tree.high
    -- It hangs back from the camera's side, so the trunk under it is seen.
    local middle = tree.z - wide * 0.3
    -- Boughs hold it.
    for bough = 0, 6 do
        local angle = (bough + 0.5) * 2 * math.pi / 7
        local out_x, out_z = math.cos(angle), math.sin(angle)
        local light = builder:light(tree.x + out_x, high, tree.z + out_z)
        local foot, tip, thick = tree.radius * 0.7, wide * 0.62, tree.radius * 0.24
        painted(builder, INK, out_x < 0 and 1 or 2, light, { { tree.x + out_x * foot - thick, high - 1.4, tree.z + out_z * foot }, { tree.x + out_x * foot + thick, high - 1.4, tree.z + out_z * foot },
            { tree.x + out_x * tip + 0.08, high + 1, tree.z + out_z * tip }, { tree.x + out_x * tip - 0.08, high + 1, tree.z + out_z * tip } })
    end
    local masses = {}
    for ring, count in ipairs({ 19, 16, 11, 6 }) do
        for index = 0, count - 1 do
            local angle, out = index * 2 * math.pi / count + ring, wide * (({ 0.86, 0.66, 0.42, 0.18 })[ring] + 0.08 * (chance(index, ring, 373) - 0.5))
            masses[#masses + 1] = { tree.x + math.cos(angle) * out, high + ({ 0.3, 1.3, 2.1, 2.7 })[ring] + 0.8 * chance(index, ring, 371), middle + math.sin(angle) * out * 0.75,
                wide * (0.15 + 0.08 * chance(index, ring, 372)), index + ring }
        end
    end
    for _, mass in ipairs(masses) do clump(builder, mass[1], mass[2], mass[3], mass[4], mass[5]) end
end

function StageGiants.giant(builder, tree)
    if tree.crown then
        great_trunk(builder, tree)
        crown(builder, tree)
    else
        trunk(builder, tree)
        roots(builder, tree)
    end
end

-- A trunk that fell across a gap: round, barked, a little flattened on top by feet, one end torn roots, one end broken.
function StageGiants.fallen(builder, log)
    local x0, x1, middle, radius = log.x - 0.45, log.x1 + 1.45, log.z + 0.5, 0.62
    local sides, top = 10, log.y + 0.1
    local function at(x, turn)
        local angle = turn * math.pi / sides
        local knot = 1 + 0.05 * math.sin(x * 2.3) + 0.04 * math.sin(x * 5.1 + turn)
        local up = math.min(top, top - 0.42 + math.sin(angle * 1.5 - 0.6) * radius * knot)
        return x, up, middle - math.cos(angle) * radius * knot
    end
    for part = 0, math.floor((x1 - x0) * 2) - 1 do
        local a, b = x0 + part / 2, math.min(x1, x0 + (part + 1) / 2)
        for side = 0, sides - 1 do
            local ax, ay, az = at(a, side); local bx, by, bz = at(b, side)
            local cx, cy, cz = at(b, side + 1); local dx, dy, dz = at(a, side + 1)
            local id = side < 6 and 0xC6 or side < 8 and 0xC8 or 0xC9
            local v = (part % 2) / 2
            polygon(builder, id, builder:light((a + b) / 2, log.y + 0.3, middle + 0.8), { { dx, dy, dz, (side % 4 + 1) / 4, v }, { cx, cy, cz, (side % 4 + 1) / 4, v + 0.5 },
                { bx, by, bz, side % 4 / 4, v + 0.5 }, { ax, ay, az, side % 4 / 4, v } })
        end
        -- Moss where the rain lies, and a furrow.
        if chance(part, log.z, 381) > 0.55 then
            local x, z, light = a + 0.2, log.z + 0.15 + 0.5 * chance(part, log.x, 382), builder:light(a, log.y + 0.3, middle)
            painted(builder, StageModels.PICTURES.tree, chance(part, 3, 383) > 0.5 and 1 or 2, light, { { x - 0.18, top + 0.012, z + 0.1 }, { x + 0.12, top + 0.012, z + 0.13 },
                { x + 0.26, top + 0.012, z }, { x + 0.05, top + 0.012, z - 0.1 }, { x - 0.2, top + 0.012, z - 0.04 } })
        end
    end
    -- The broken end, its rings showing toward the camera's side.
    local light = builder:light(x1, log.y + 0.5, middle + 0.5)
    for ring, number in ipairs({ 3, 0, 1, 0 }) do
        local size, points = radius * (1.02 - ring * 0.2), {}
        for step = 0, 9 do
            local angle = step * math.pi / 5
            points[#points + 1] = { x1 + 0.06 * ring * 0.3 + math.cos(angle) * size * 0.4, top - 0.4 + math.sin(angle) * size * 0.8, middle + 0.3 + ring * 0.012 - math.sin(angle) * size * 0.25 }
        end
        painted(builder, INK, number, light, points)
    end
end

return StageGiants
