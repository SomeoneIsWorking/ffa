-- The furniture of a hand-designed room (`thing` records of data/diorama/stages/*.stage) and the light
-- indoors. Each piece is modelled as the thing it is and wears FFA's own picture of it. Only what faces
-- the camera, from the south and above, is built.
local StageModels = require("love.render.stage_models")

local StageFurniture = {}

-- FFA's indoor pictures ($xx metatiles of map $06's tileset).
local PICTURES = { brazier = 0x16, bench = { 0x17, 0x18, 0x19 }, bench_end = 0x62, rug = 0x38, carpet = 0x36, crate = 0x26 }
local PIXEL = 1 / 16
local SIDES = 12
-- Pictures whose slots carry the colours of what FFA leaves out: wood, red cloth, sky and glaze, flame and brass, leaves, stone.
local WOOD, CLOTH, SKY, BRASS, LEAF, STONE = 0x17, 0x38, 0x12, 0x16, 0x3B, 0x28
-- How far a layer lies before the one it is painted over.
local LAYER = 0.012
-- The room is dim, warm toward its braziers and pale before its windows.
local AMBIENT = { 0.80, 0.77, 0.75 }
local GLOW = { brazier = { 0.22, 0.18, 0.08, height = 1.2, reach = 6 }, window = { 0.17, 0.2, 0.23, height = 0.2, reach = 3.2, before = 1.2 } }
-- Laid on the floor or hung on a wall: these throw no shade into a corner.
local FLAT = { rug = true, carpet = true, shutter = true, window = true, shelf = true, arms = true, wares = true }
local COUNTER = 0.72
-- How far what hangs on a wall stands out from it, over its posts.
local HUNG = 0.05
local CORNER, CORNER_REACH = 0.22, 0.4

function StageFurniture.light(builder, x, y, z)
    local glow = { 0, 0, 0 }
    for _, thing in ipairs(builder.stage.things) do
        local lamp = GLOW[thing.kind]
        if lamp then
            local dx, dy = x - thing.x - thing.width / 2, y - (lamp.before and 0 or thing.y) - lamp.height
            local dz = z - thing.z - 0.5 - (lamp.before or 0)
            local near = 1 - math.sqrt(dx * dx + dy * dy + dz * dz) / lamp.reach
            for channel = 1, 3 do glow[channel] = math.max(glow[channel], lamp[channel] * near) end
        end
    end
    local shade = 1
    for step = 0, 7 do
        local angle = step * math.pi / 4
        local at_x, at_z = x + math.cos(angle) * CORNER_REACH, z + math.sin(angle) * CORNER_REACH
        local height = builder:height(at_x, at_z)
        for _, thing in ipairs(builder.stage.things) do
            if not FLAT[thing.kind] and at_x > thing.x + 0.08 and at_x < thing.x + thing.width - 0.08
                and at_z > thing.z + 0.08 and at_z < thing.z + thing.length - 0.02 then
                height = math.max(height, thing.y + 0.45)
            end
        end
        if height > y + 0.3 then shade = shade - CORNER / 4 end
    end
    local light = {}
    for channel = 1, 3 do light[channel] = math.min(1, shade * (AMBIENT[channel] + glow[channel])) end
    return light
end

local function quad(builder, id, light, x0, y0, z0, x1, y1, z1, u0, v0, u1, v1)
    StageModels.polygon(builder, id, light, { { x0, y0, z0, u0, v1 }, { x1, y0, z0, u1, v1 }, { x1, y1, z1, u1, v0 }, { x0, y1, z1, u0, v0 } })
end

-- A box's top and front, showing the parts of a picture given as { top row, last row } in pixels.
local function box(builder, id, x0, x1, z0, z1, ground, height, top, front)
    quad(builder, id, builder:light((x0 + x1) / 2, ground + height, (z0 + z1) / 2), x0, ground + height, z1, x1, ground + height, z0,
        0, top[1] * PIXEL, 1, top[2] * PIXEL)
    quad(builder, id, builder:light((x0 + x1) / 2, ground + height / 2, z1 + 0.1), x0, ground, z1, x1, ground + height, z1,
        0, front[1] * PIXEL, 1, front[2] * PIXEL)
end

-- A turned shape: rings of { radius, height, v } from the bottom up, its skin showing the front half of a
-- picture between columns `u0` and `u1`, and a lid showing an ellipse of the picture.
local function turned(builder, id, x, z, ground, rings, u0, u1, lid)
    local light = builder:light(x, ground + 0.4, z + 0.5)
    for step = 0, SIDES / 2 - 1 do
        local a, b = step * 2 * math.pi / SIDES, (step + 1) * 2 * math.pi / SIDES
        local function at(ring, angle)
            return { x - math.cos(angle) * ring[1], ground + ring[2], z + math.sin(angle) * ring[1],
                u0 + (u1 - u0) * (1 - math.cos(angle)) / 2, ring[3] }
        end
        for index = 1, #rings - 1 do
            StageModels.polygon(builder, id, light, { at(rings[index], a), at(rings[index], b), at(rings[index + 1], b), at(rings[index + 1], a) })
        end
    end
    local top, points = rings[#rings], {}
    for step = 0, SIDES - 1 do
        local angle = step * 2 * math.pi / SIDES
        local dx, dz = math.cos(angle), math.sin(angle)
        points[#points + 1] = { x + dx * top[1], ground + top[2], z + dz * top[1], lid[1] + dx * lid[3], lid[2] + dz * lid[4] }
    end
    StageModels.polygon(builder, id, builder:light(x, ground + top[2], z), points)
end

-- A round of wood on a turned foot: a boarded top with a dark rim and a worn edge, `radius` wide and `high` off the floor.
local function round_top(builder, thing, radius, high, foot, boards)
    local x, z, ground = thing.x + 0.5, thing.z + 0.5, thing.y
    local light = builder:light(x, ground + high, z)
    local front = builder:light(x, ground + high / 2, z + radius)
    local function at(angle, reach, y) return { x + math.cos(angle) * reach, ground + y, z + math.sin(angle) * reach } end
    local function skirt(number, low_reach, low, high_reach, top, lit)
        for step = 0, SIDES - 1 do
            local a, b = math.pi - step * math.pi / SIDES, math.pi - (step + 1) * math.pi / SIDES
            StageModels.painted(builder, WOOD, number, StageModels.scaled(lit, 1.1 - 0.35 * step / SIDES), { at(a, low_reach, low), at(b, low_reach, low), at(b, high_reach, top), at(a, high_reach, top) })
        end
    end
    local function disc(number, reach, y)
        local points = {}
        for step = 0, SIDES * 2 - 1 do points[#points + 1] = at(-step * math.pi / SIDES, reach, y) end
        StageModels.painted(builder, WOOD, number, light, points)
    end
    skirt(3, foot * 1.9, 0, foot * 1.6, 0.07, front)
    skirt(2, foot * 1.3, 0.07, foot, high - 0.1, front)
    skirt(3, radius, high - 0.13, radius, high, front)
    skirt(2, radius + LAYER, high - 0.1, radius + LAYER, high - 0.03, front)
    disc(3, radius, high)
    disc(1, radius - 0.035, high + LAYER)
    -- Seams between the boards, and light along the edge of each.
    for seam = 1, boards - 1 do
        local offset = (seam / boards * 2 - 1) * (radius - 0.035)
        local half = math.sqrt((radius - 0.05) ^ 2 - offset ^ 2)
        for line, look in ipairs({ { 2, 0.014 }, { 0, 0.012 } }) do
            local middle = z + offset + (line - 1) * 0.028
            StageModels.painted(builder, WOOD, look[1], light, { { x - half, ground + high + LAYER * 2, middle + look[2] }, { x + half, ground + high + LAYER * 2, middle + look[2] },
                { x + half, ground + high + LAYER * 2, middle - look[2] }, { x - half, ground + high + LAYER * 2, middle - look[2] } })
        end
    end
end

function StageFurniture.stool(builder, thing) round_top(builder, thing, 0.32, 0.42, 0.13, 2) end

StageFurniture["table"] = function(builder, thing) round_top(builder, thing, 0.5, 0.74, 0.12, 4) end

-- FFA's pot: wide and squat, pale glaze in steps up to a broad open mouth, its belly rounding in to a small foot with a
-- dotted band about it. Each ring is { radius, height, the slot of the band above it }.
local POT = { { 0.2, 0, 3 }, { 0.22, 0.03, 0 } }
local BELLY = { radius = 0.485, middle = 0.36, foot = 0.22 }
-- The belly's radius at a height: a quarter round from the foot to the widest part.
local function belly(y)
    local up = (BELLY.middle - y) / (BELLY.middle - 0.03)
    return BELLY.foot + (BELLY.radius - BELLY.foot) * math.sqrt(math.max(0, 1 - up * up))
end
for part = 1, 7 do
    local y = BELLY.middle - (BELLY.middle - 0.03) * math.cos(part / 8 * math.pi / 2)
    POT[#POT + 1] = { belly(y), y, 0 }
end
for _, ring in ipairs({ { 0.485, 0.36, 0 }, { 0.482, 0.44, 0 }, { 0.465, 0.52, 3 }, { 0.448, 0.55, 0 }, { 0.41, 0.61, 1 }, { 0.385, 0.63, 3 }, { 0.365, 0.64, 0 }, { 0.305, 0.69, 3 },
    { 0.285, 0.7, 0 }, { 0.275, 0.76, 0 }, { 0.215, 0.78 } }) do POT[#POT + 1] = ring end
local POT_SIDES, POT_DOTS = 28, 11
function StageFurniture.jar(builder, thing)
    local x, z, ground = thing.x + 0.5, thing.z + 0.52, thing.y
    local light = builder:light(x, ground + 0.6, z + 0.55)
    local function at(angle, radius, y) return { x + math.cos(angle) * radius, ground + y, z + math.sin(angle) * radius } end
    -- Lit from the west, as FFA's shadows fall to the east, and darker where the belly turns under.
    local function lit(angle, y)
        local under = math.max(0, 1 - y / BELLY.middle)
        return StageModels.scaled(light, (0.95 - 0.2 * math.cos(angle)) * (1 - 0.55 * under ^ 1.3))
    end
    for step = 0, POT_SIDES - 1 do
        local a, b = -step * 2 * math.pi / POT_SIDES, -(step + 1) * 2 * math.pi / POT_SIDES
        for index = 1, #POT - 1 do
            local low, high = POT[index], POT[index + 1]
            StageModels.painted(builder, WOOD, low[3], lit((a + b) / 2, (low[2] + high[2]) / 2), { at(a, low[1], low[2]), at(b, low[1], low[2]), at(b, high[1], high[2]), at(a, high[1], high[2]) })
        end
    end
    -- The dots, two rows out of step, following the curve on the half that is seen.
    for dot = 0, POT_DOTS - 1 do
        local angle = math.pi - (dot + 0.5) * math.pi / POT_DOTS
        local y, reach = dot % 2 == 0 and 0.27 or 0.39, 0.075
        local low, high = belly(y) + 0.012, belly(y + 0.07) + 0.012
        StageModels.painted(builder, CLOTH, 2, lit(angle, y + 0.1), { at(angle + reach, low, y), at(angle - reach, low, y), at(angle - reach, high, y + 0.07), at(angle + reach, high, y + 0.07) })
    end
    for ring, look in ipairs({ { 0.22, 2, 0.76 }, { 0.2, 3, 0.76 } }) do
        local points = {}
        for step = 0, POT_SIDES - 1 do points[#points + 1] = at(-step * 2 * math.pi / POT_SIDES, look[1], look[3] + 0.02 + ring * LAYER) end
        for _, point in ipairs(points) do point[3] = point[3] + (ring - 1) * 0.02 end
        StageModels.painted(builder, WOOD, look[2], light, points)
    end
end

-- A bed, two cells long: `bed` is its head and `bedfoot` its foot. Bedclothes are strips running across the bed, higher in
-- the middle than over the edges of the mattress: { how far across, how much of the swell }.
local SWELL = { { 0, -0.2 }, { 0.05, 0.25 }, { 0.16, 0.8 }, { 0.36, 1 }, { 0.64, 1 }, { 0.84, 0.8 }, { 0.95, 0.25 }, { 1, -0.2 } }
local MATTRESS, BED_INSET = 0.42, 0.1

-- Cloth from (z0, y0) in the south to (z1, y1) in the north, swelling by `rise` between x0 and x1.
local function cloth(builder, id, number, x0, x1, z0, y0, z1, y1, rise)
    local light = builder:light((x0 + x1) / 2, math.max(y0, y1) + 0.3, (z0 + z1) / 2)
    for index = 1, #SWELL - 1 do
        local a, b = SWELL[index], SWELL[index + 1]
        local ax, bx = x0 + (x1 - x0) * a[1], x0 + (x1 - x0) * b[1]
        -- The hanging sides are in shade.
        local lit = StageModels.scaled(light, (index == 1 or index == #SWELL - 1) and 0.68 or (index == 2 or index == #SWELL - 2) and 0.88 or 1.06)
        StageModels.painted(builder, id, number, lit, { { ax, y0 + rise * a[2], z0 }, { bx, y0 + rise * b[2], z0 },
            { bx, y1 + rise * b[2], z1 }, { ax, y1 + rise * a[2], z1 } })
    end
end

-- An end of the bedstead: a board of upright planks between two knobbed posts, under a rail.
local function bed_end(builder, x0, x1, ground, z, height)
    local light = builder:light((x0 + x1) / 2, ground + height, z + 0.3)
    local function board(number, left, low, right, high, forward)
        StageModels.painted(builder, WOOD, number, light, { { left, low, z + forward }, { right, low, z + forward }, { right, high, z + forward }, { left, high, z + forward } })
    end
    board(3, x0, ground, x1, ground + height, 0)
    local planks = 4
    local wide = (x1 - x0 - 0.2) / planks
    for plank = 0, planks - 1 do
        local left = x0 + 0.1 + plank * wide
        board(2, left + 0.015, ground + 0.06, left + wide - 0.015, ground + height - 0.12, LAYER)
    end
    -- The rail and its worn upper edge.
    board(1, x0 + 0.04, ground + height - 0.13, x1 - 0.04, ground + height - 0.03, LAYER)
    StageModels.painted(builder, WOOD, 1, light, { { x0, ground + height, z }, { x1, ground + height, z }, { x1, ground + height, z - 0.07 }, { x0, ground + height, z - 0.07 } })
    for _, x in ipairs({ x0 + 0.05, x1 - 0.05 }) do
        board(3, x - 0.08, ground, x + 0.08, ground + height + 0.15, LAYER * 2)
        board(1, x - 0.045, ground + 0.03, x + 0.045, ground + height + 0.02, LAYER * 3)
        board(0, x - 0.045, ground + height + 0.05, x + 0.03, ground + height + 0.12, LAYER * 3)
    end
end

function StageFurniture.bed(builder, thing)
    local x0, x1, top, z = thing.x + 0.03, thing.x + 0.97, thing.y + MATTRESS, thing.z
    bed_end(builder, x0, x1, thing.y, z + 0.1, 0.98)
    local left, right = thing.x + BED_INSET, thing.x + 1 - BED_INSET
    cloth(builder, WOOD, 0, left, right, z + 0.78, top, z + 0.1, top, 0.06)
    -- The pillow: up over its belly and down again, plump in the middle, a crease of shade in front of it.
    cloth(builder, WOOD, 1, left + 0.05, right - 0.05, z + 0.62, top + 0.065, z + 0.56, top + 0.07, 0.03)
    local belly = { { 0.57, 0.06 }, { 0.52, 0.15 }, { 0.42, 0.2 }, { 0.28, 0.2 }, { 0.16, 0.13 } }
    for index = 1, #belly - 1 do
        local a, b = belly[index], belly[index + 1]
        cloth(builder, WOOD, 0, left + 0.06, right - 0.06, z + a[1], top + a[2], z + b[1], top + b[2], 0.07)
    end
    -- The sheet turned down over the blanket.
    cloth(builder, SKY, 2, left - 0.05, right + 0.05, z + 1, top + 0.08, z + 0.72, top + 0.08, 0.09)
    cloth(builder, WOOD, 1, left - 0.055, right + 0.055, z + 0.88, top + 0.09, z + 0.84, top + 0.095, 0.09)
    cloth(builder, WOOD, 0, left - 0.055, right + 0.055, z + 0.84, top + 0.1, z + 0.68, top + 0.1, 0.09)
end

function StageFurniture.bedfoot(builder, thing)
    local top, z = thing.y + MATTRESS, thing.z
    local left, right = thing.x + BED_INSET - 0.05, thing.x + 1 - BED_INSET + 0.05
    cloth(builder, SKY, 2, left, right, z + 0.7, top + 0.07, z, top + 0.08, 0.09)
    cloth(builder, SKY, 2, left, right, z + 0.86, top - 0.06, z + 0.7, top + 0.07, 0.09)
    -- Two woven bands across the blanket.
    for _, at in ipairs({ 0.2, 0.44 }) do cloth(builder, SKY, 1, left, right, z + at + 0.07, top + 0.09, z + at, top + 0.09, 0.09) end
    bed_end(builder, thing.x + 0.03, thing.x + 0.97, thing.y, z + 0.9, 0.46)
end

function StageFurniture.bench(builder, thing)
    for x = thing.x, thing.x + thing.width - 1 do
        local first, last = x == thing.x, x == thing.x + thing.width - 1
        local id = thing.width == 1 and PICTURES.bench_end or PICTURES.bench[first and 1 or last and 3 or 2]
        local x0, x1 = x + (first and 0.03 or 0), x + 1 - (last and 0.03 or 0)
        if thing.width == 1 then
            box(builder, id, x0, x1, thing.z + 0.02, thing.z + 1.02, thing.y, COUNTER, { 0, 16 }, { 12, 16 })
        else
            -- Thick boards on a trestle: the top, its edge, and the dark under it.
            box(builder, id, x0, x1, thing.z, thing.z + 0.96, thing.y + 0.54, 0.18, { 0, 13 }, { 12.5, 14.5 })
            quad(builder, id, builder:light(x + 0.5, thing.y + 0.2, thing.z + 1.1), x0, thing.y, thing.z + 0.84, x1, thing.y + 0.54,
                thing.z + 0.84, 0, 8 / 16, 1, 13 / 16)
        end
    end
end

local function laid(id)
    return function(builder, thing)
        for z = thing.z, thing.z + thing.length - 1 do
            for x = thing.x, thing.x + thing.width - 1 do box(builder, id, x, x + 1, z, z + 1, thing.y, 0.03, { 0, 16 }, { 15, 16 }) end
        end
    end
end
StageFurniture.rug, StageFurniture.carpet = laid(PICTURES.rug), laid(PICTURES.carpet)

-- A crate, its sides braced with crossed planks as FFA draws it, under a lid of boards.
function StageFurniture.crate(builder, thing)
    local x0, x1, z0, z1, high = thing.x + 0.05, thing.x + 0.95, thing.z + 0.08, thing.z + 0.96, 0.92
    quad(builder, PICTURES.crate, builder:light(thing.x + 0.5, thing.y + 0.4, z1 + 0.1), x0, thing.y, z1, x1, thing.y + high, z1, 0, 0, 1, 1)
    quad(builder, PICTURES.bench_end, builder:light(thing.x + 0.5, thing.y + high, thing.z + 0.5), x0, thing.y + high, z1, x1, thing.y + high, z0, 0, 0, 1, 1)
end

-- An upright rectangle facing the camera, in one colour of a picture.
local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    StageModels.painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

-- A window in the far wall: daylight in small panes, curtains drawn back, a pot of leaves on the sill.
function StageFurniture.window(builder, thing)
    local z, bright = thing.z + 1 + HUNG, { 1, 1, 1 }
    local light = builder:light(thing.x + 0.5, 1.2, z + 0.4)
    local x0, x1, low, high = thing.x + 0.08, thing.x + thing.width - 0.08, 0.86, 1.98
    plate(builder, WOOD, 3, light, x0, low, x1, high, z)
    plate(builder, WOOD, 1, light, x0 + 0.04, low + 0.04, x1 - 0.04, high - 0.04, z + LAYER)
    plate(builder, WOOD, 3, light, x0 + 0.1, low + 0.1, x1 - 0.1, high - 0.1, z + LAYER * 2)
    local panes = thing.width * 2
    local wide = (x1 - x0 - 0.24) / panes
    for column = 0, panes - 1 do
        for row = 0, 1 do
            local left, bottom = x0 + 0.12 + column * wide + 0.02, low + 0.12 + row * 0.45
            plate(builder, SKY, row, bright, left, bottom, left + wide - 0.04, bottom + 0.41, z + LAYER * 3)
            if row == 0 then plate(builder, LEAF, 1, bright, left, bottom, left + wide - 0.04, bottom + 0.14 + 0.06 * (column % 2), z + LAYER * 4) end
        end
    end
    for _, side in ipairs({ -1, 1 }) do
        local edge = side < 0 and x0 - 0.05 or x1 + 0.05
        for fold = 0, 2 do
            local a, b = edge - side * fold * 0.085, edge - side * (fold + 1) * 0.085
            local tie = edge - side * 0.08
            local number = fold == 1 and 2 or 1
            local function drape(top_a, top_b, y1, low_a, low_b, y0)
                local left, right = low_a, low_b
                local up, over = top_a, top_b
                if side > 0 then left, right, up, over = low_b, low_a, top_b, top_a end
                StageModels.painted(builder, CLOTH, number, light, { { left, y0, z + 0.06 }, { right, y0, z + 0.06 }, { over, y1, z + 0.06 }, { up, y1, z + 0.06 } })
            end
            local gather_a, gather_b = edge + (a - edge) * 0.6, edge + (b - edge) * 0.6
            drape(a - side * 0.02 * fold, b - side * 0.05 * fold, high + 0.02, gather_a, gather_b, low + 0.42)
            drape(gather_a, gather_b, low + 0.42, a, b, low - 0.08)
            plate(builder, BRASS, 1, light, math.min(edge, tie - side * 0.09), low + 0.38, math.max(edge, tie - side * 0.09), low + 0.45, z + 0.07)
        end
    end
    plate(builder, WOOD, 3, light, x0 - 0.12, high, x1 + 0.12, high + 0.07, z + 0.08)
    -- The sill.
    StageModels.painted(builder, WOOD, 0, light, { { x0 - 0.04, low, z + 0.2 }, { x1 + 0.04, low, z + 0.2 }, { x1 + 0.04, low, z }, { x0 - 0.04, low, z } })
    plate(builder, WOOD, 2, light, x0 - 0.04, low - 0.08, x1 + 0.04, low, z + 0.2)
end

-- Something small for a shelf or a counter, by turns: a jug, a bottle, a bowl, a leaning row of books.
local function ware(builder, x, y, z, turn)
    local light = builder:light(x, y + 0.2, z + 0.4)
    if turn % 4 == 0 then
        plate(builder, CLOTH, 3, light, x - 0.15, y, x + 0.15, y + 0.3, z)
        plate(builder, CLOTH, 2, light, x - 0.12, y + 0.03, x + 0.12, y + 0.27, z + LAYER)
        plate(builder, CLOTH, 1, light, x - 0.09, y + 0.09, x, y + 0.24, z + LAYER * 2)
        plate(builder, CLOTH, 3, light, x - 0.09, y + 0.3, x + 0.09, y + 0.4, z)
    elseif turn % 4 == 1 then
        plate(builder, SKY, 3, light, x - 0.11, y, x + 0.11, y + 0.28, z)
        plate(builder, SKY, 1, light, x - 0.08, y + 0.03, x + 0.08, y + 0.25, z + LAYER)
        plate(builder, SKY, 0, light, x - 0.06, y + 0.08, x - 0.02, y + 0.2, z + LAYER * 2)
        plate(builder, SKY, 3, light, x - 0.05, y + 0.28, x + 0.05, y + 0.42, z)
        plate(builder, WOOD, 1, light, x - 0.04, y + 0.38, x + 0.04, y + 0.45, z + LAYER)
    elseif turn % 4 == 2 then
        StageModels.painted(builder, WOOD, 3, light, { { x - 0.1, y, z }, { x + 0.1, y, z }, { x + 0.18, y + 0.2, z }, { x - 0.18, y + 0.2, z } })
        StageModels.painted(builder, WOOD, 0, light, { { x - 0.08, y + 0.03, z + LAYER }, { x + 0.08, y + 0.03, z + LAYER }, { x + 0.14, y + 0.17, z + LAYER }, { x - 0.14, y + 0.17, z + LAYER } })
    else
        for book, look in ipairs({ { CLOTH, 2, 0.34 }, { SKY, 2, 0.38 }, { LEAF, 2, 0.31 }, { BRASS, 1, 0.36 } }) do
            local left = x - 0.2 + (book - 1) * 0.1
            plate(builder, look[1], 3, light, left, y, left + 0.1, y + look[3], z)
            plate(builder, look[1], look[2], light, left + 0.015, y + 0.02, left + 0.085, y + look[3] - 0.03, z + LAYER)
        end
    end
end

-- Two boards on the far wall, with a household's or a trader's things on them.
function StageFurniture.shelf(builder, thing)
    local z = thing.z + 1 + HUNG
    local x0, x1 = thing.x + 0.06, thing.x + thing.width - 0.06
    for level, y in ipairs({ 0.98, 1.56 }) do
        local light = builder:light((x0 + x1) / 2, y, z + 0.4)
        StageModels.painted(builder, WOOD, 1, light, { { x0, y, z + 0.32 }, { x1, y, z + 0.32 }, { x1, y, z }, { x0, y, z } })
        plate(builder, WOOD, 3, light, x0, y - 0.1, x1, y, z + 0.32)
        plate(builder, WOOD, 1, light, x0 + 0.02, y - 0.075, x1 - 0.02, y - 0.02, z + 0.32 + LAYER)
        for place = 0, thing.width * 2 - 1 do
            ware(builder, thing.x + 0.3 + place * 0.47, y, z + 0.18, place * 3 + level * 2 + thing.x)
        end
    end
end

-- Goods laid out on a counter, between trader and customer.
function StageFurniture.wares(builder, thing)
    for place = 0, thing.width * 2 - 1 do ware(builder, thing.x + 0.28 + place * 0.45, thing.y + COUNTER, thing.z + 0.4 + 0.12 * (place % 2), place + thing.x) end
end

-- Arms on the far wall: two crossed swords behind a round shield, to each cell.
function StageFurniture.arms(builder, thing)
    local z = thing.z + 1 + HUNG
    for cell = thing.x, thing.x + thing.width - 1 do
        local x, y = cell + 0.5, 1.4
        local light = builder:light(x, y, z + 0.4)
        for _, side in ipairs({ -1, 1 }) do
            local dx, dy = side * 0.62, 0.78
            local function stroke(id, number, from, to, thick, layer)
                local nx, ny = -dy * thick / 2, dx * thick / 2
                local ax, ay, bx, by = x + dx * from, y + dy * from, x + dx * to, y + dy * to
                StageModels.painted(builder, id, number, light, { { ax - nx, ay - ny, layer }, { bx - nx, by - ny, layer }, { bx + nx, by + ny, layer }, { ax + nx, ay + ny, layer } })
            end
            local layer = z + (side + 1) * LAYER * 3
            stroke(SKY, 3, -0.42, 0.72, 0.2, layer)
            stroke(SKY, 0, -0.4, 0.69, 0.12, layer + LAYER)
            stroke(SKY, 1, -0.4, 0.67, 0.045, layer + LAYER * 2)
            stroke(WOOD, 3, -0.72, -0.44, 0.13, layer)
            stroke(BRASS, 1, -0.47, -0.39, 0.42, layer + LAYER * 2)
        end
        for ring, look in ipairs({ { CLOTH, 3, 0.36 }, { BRASS, 1, 0.33 }, { CLOTH, 2, 0.26 }, { BRASS, 0, 0.09 } }) do
            local points = {}
            for step = 0, SIDES - 1 do
                local angle = step * 2 * math.pi / SIDES
                points[#points + 1] = { x + math.cos(angle) * look[3], y + math.sin(angle) * look[3] * 1.15, z + 0.09 + ring * LAYER }
            end
            StageModels.painted(builder, look[1], look[2], light, points)
        end
    end
end

-- The shut door in the far wall, two cells wide, that FFA draws as a round-topped shutter: two leaves of dark oak under
-- a stone arch, banded with iron, a ring on each.
local ARCH = { half = 0.7, spring = 1.42, rise = 0.6, stone = 0.2, stones = 9, planks = 4 }
function StageFurniture.shutter(builder, thing)
    local x, z = thing.x + 1, thing.z + 1 + HUNG * 2.4
    local light = builder:light(x, 1.2, z + 0.6)
    local dim = StageModels.scaled(light, 0.62)
    -- How high the opening is at a distance from its middle.
    local function crown(off) return ARCH.spring + ARCH.rise * math.sqrt(math.max(0, 1 - (off / ARCH.half) ^ 2)) end
    -- The jambs, course on course, then the arch stones and a keystone that stands proud of them.
    for _, side in ipairs({ -1, 1 }) do
        for course = 0, 3 do
            local wide, y = ARCH.stone + (course % 2) * 0.07, course * ARCH.spring / 4
            local a, b = x + side * ARCH.half, x + side * (ARCH.half + wide)
            local left, right = math.min(a, b), math.max(a, b)
            plate(builder, STONE, 3, light, left - 0.02, y, right + 0.02, y + ARCH.spring / 4, z)
            plate(builder, STONE, 1, StageModels.scaled(light, 0.86 + 0.08 * (course % 2)), left + 0.01, y + 0.025, right - 0.01, y + ARCH.spring / 4 - 0.025, z + LAYER)
        end
    end
    local function around(angle, grow) return x - math.cos(angle) * (ARCH.half + grow), ARCH.spring + math.sin(angle) * (ARCH.rise + grow) end
    for stone = 0, ARCH.stones - 1 do
        local key = stone == (ARCH.stones - 1) / 2
        for ring, look in ipairs({ { 3, 0 }, { 1, 0.045 } }) do
            local a, b = (stone + look[2]) * math.pi / ARCH.stones, (stone + 1 - look[2]) * math.pi / ARCH.stones
            local low, high = look[2] * 0.4, ARCH.stone + (key and 0.08 or 0) - look[2] * 0.4 + (ring == 1 and 0.02 or 0)
            local ax, ay = around(a, low); local bx, by = around(b, low)
            local cx, cy = around(b, high); local dx, dy = around(a, high)
            local at = z + (ring - 1) * LAYER + (key and LAYER * 2 or 0)
            StageModels.painted(builder, STONE, look[1], StageModels.scaled(light, key and 1.05 or 0.84 + 0.1 * (stone % 2)), { { ax, ay, at }, { bx, by, at }, { cx, cy, at }, { dx, dy, at } })
        end
    end
    -- The leaves lie back in the arch: dark first, then plank by plank up to the curve.
    local count = ARCH.planks * 2
    local wide = ARCH.half * 2 / count
    local function slab(id, number, lit, from, to, low, inset, at)
        for part = 0, 3 do
            local a, b = from + (to - from) * part / 4, from + (to - from) * (part + 1) / 4
            StageModels.painted(builder, id, number, lit, { { x + a, low, at }, { x + b, low, at }, { x + b, crown(b) - inset, at }, { x + a, crown(a) - inset, at } })
        end
    end
    slab(WOOD, 3, dim, -ARCH.half, ARCH.half, 0, 0, z)
    for plank = 0, count - 1 do
        local from = -ARCH.half + plank * wide
        local meeting = plank == ARCH.planks and 0.02 or 0
        local lit = StageModels.scaled(light, 0.86 + 0.16 * StageModels.chance(plank, thing.x, 81))
        slab(WOOD, 2, lit, from + 0.012 + meeting, from + wide - 0.012, 0.04, 0.09, z + LAYER)
        slab(WOOD, 1, StageModels.scaled(lit, 0.8), from + 0.012 + meeting, from + 0.034 + meeting, 0.04, 0.09, z + LAYER * 2)
    end
    for _, side in ipairs({ -1, 1 }) do
        for _, y in ipairs({ 0.32, 1.2 }) do
            local a, b = x + side * 0.05, x + side * (ARCH.half - 0.03)
            local left, right = math.min(a, b), math.max(a, b)
            plate(builder, STONE, 3, light, left, y, right, y + 0.15, z + LAYER * 3)
            plate(builder, STONE, 2, light, left, y + 0.09, right, y + 0.13, z + LAYER * 4)
            for stud = 0, 2 do plate(builder, STONE, 1, light, left + 0.08 + stud * 0.2, y + 0.05, left + 0.13 + stud * 0.2, y + 0.1, z + LAYER * 5) end
        end
        -- The ring, hung from its plate.
        local rx, ry = x + side * 0.15, 0.78
        local function round(id, number, radius, at)
            local points = {}
            for step = 0, 11 do points[#points + 1] = { rx + math.cos(step * math.pi / 6) * radius, ry + math.sin(step * math.pi / 6) * radius * 1.25, at } end
            StageModels.painted(builder, id, number, light, points)
        end
        round(BRASS, 3, 0.125, z + LAYER * 3)
        round(BRASS, 1, 0.105, z + LAYER * 4)
        round(WOOD, 2, 0.06, z + LAYER * 5)
        plate(builder, BRASS, 0, light, rx - 0.035, ry + 0.1, rx + 0.035, ry + 0.18, z + LAYER * 5)
    end
end

-- A stone foot with a bowl of fire; the flames lick in the draught.
function StageFurniture.brazier(builder, thing)
    local x, z, ground = thing.x + 0.5, thing.z + 0.55, thing.y
    turned(builder, PICTURES.brazier, x, z, ground, { { 0.26, 0, 15 / 16 }, { 0.12, 0.18, 13 / 16 }, { 0.1, 0.42, 12 / 16 },
        { 0.27, 0.62, 10.5 / 16 }, { 0.29, 0.7, 10 / 16 } }, 5 / 16, 11 / 16, { 0.5, 8 / 16, 2 / 16, 1.5 / 16 })
    local bright = { 1, 1, 1 }
    for tongue = -1, 1 do
        local at_x, at_z = x + tongue * 0.15, z + 0.12 + (tongue == 0 and 0.04 or 0)
        local height = tongue == 0 and 0.95 or 0.6
        for ring, number in ipairs({ 2, 1, 0 }) do
            local size, front = 1.25 - ring * 0.27, at_z + ring * 0.03
            StageModels.painted(builder, PICTURES.brazier, number, bright, { { at_x, ground + 0.62, front }, { at_x + 0.15 * size, ground + 0.62 + height * 0.3 * size, front },
                { at_x + tongue * 0.05, ground + 0.62 + height * size, front, 0.8 }, { at_x - 0.15 * size, ground + 0.62 + height * 0.3 * size, front } })
        end
    end
end

return StageFurniture
