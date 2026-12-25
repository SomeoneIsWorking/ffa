-- A town's houses and barrels at their full size (`townhouse` and `barrel` records). A house is FFA's of map $0E:
-- whitewashed walls, a round-topped door, a red tiled roof with two half-timbered gables, and its trade's sign
-- between them. The little houses of love/render/stage_village.lua are the same ones seen from the world.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageTown = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local HERO = Projection.UPRIGHT
-- Pictures of the overworld whose slots carry the roofs' and the walls' colours; and FFA's pantiles.
local ROOF, WALL, BLOOM, WELL = 0x0D, 0x0E, 0x4A, 0x0A
local ROCK, ROCK_SHADE, DOOR, LEAVES = StageModels.PICTURES.rock, StageModels.PICTURES.rock_shade, StageModels.PICTURES.door, StageModels.PICTURES.bush
local PIXEL = 1 / 16
-- How far a layer lies before the one it is painted over.
local LAYER = 0.012
-- The front wall stands this far inside its cell; the roof's ridge runs over the middle of the house.
local INSET, SLACK, FOOTING = 0.12, 0.4, 0.2
local STOREY, UPPER_STOREY, RISE, EAVE, VERGE = HERO * 1.2, 1.25, 1.55, 0.28, 0.16
local COURSES = 7
local GABLE = { half = 0.62, rise = 1.0, out = 0.12 }

-- A house's walls up to its eaves, and how deep it is under its roof.
local function size(house)
    return STOREY + UPPER_STOREY * (house.storeys - 1), house.depth - SLACK
end

-- The height of a house's ridge over its ground.
function StageTown.top(house) return size(house) + RISE end

-- The roof's height over the ground at a distance behind the south edge of the front cell, nil past its eaves.
function StageTown.roof_height(behind, house)
    local eave_height, depth = size(house)
    local inside, half = behind - INSET, depth / 2
    if inside < -EAVE or inside > depth + EAVE then return nil end
    return eave_height + RISE * (1 - math.abs(inside - half) / half)
end

-- An upright rectangle facing the camera.
local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function textured(builder, id, light, x0, y0, z0, x1, y1, z1, u0, v0, u1, v1)
    polygon(builder, id, light, { { x0, y0, z0, u0, v1 }, { x1, y0, z0, u1, v1 }, { x1, y1, z1, u1, v0 }, { x0, y1, z1, u0, v0 } })
end

-- A timber from one point of a wall to another.
local function beam(builder, light, ax, ay, bx, by, z, thick)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    local nx, ny = -dy / length * thick / 2, dx / length * thick / 2
    painted(builder, WALL, 3, light, { { ax - nx, ay - ny, z }, { ax + nx, ay + ny, z }, { bx + nx, by + ny, z }, { bx - nx, by - ny, z } })
    painted(builder, WALL, 2, light, { { ax - nx * 0.4, ay - ny * 0.4, z + LAYER }, { ax + nx * 0.7, ay + ny * 0.7, z + LAYER },
        { bx + nx * 0.7, by + ny * 0.7, z + LAYER }, { bx - nx * 0.4, by - ny * 0.4, z + LAYER } })
end

-- FFA's pair of narrow windows, in one frame, with shutters laid back and a box of flowers on the sill.
local function window(builder, light, x, ground, z)
    local low, high = ground + 0.92, ground + 1.72
    plate(builder, WALL, 3, light, x - 0.3, low - 0.05, x + 0.3, high + 0.06, z)
    plate(builder, WALL, 1, light, x - 0.27, low - 0.02, x + 0.27, high + 0.03, z + LAYER)
    for _, side in ipairs({ -1, 1 }) do
        local pane = x + side * 0.13
        plate(builder, WALL, 3, light, pane - 0.1, low + 0.02, pane + 0.1, high - 0.02, z + LAYER * 2)
        plate(builder, WALL, 2, light, pane - 0.07, low + 0.42, pane + 0.07, high - 0.05, z + LAYER * 3)
        plate(builder, WALL, 0, light, pane - 0.06, low + 0.6, pane - 0.01, high - 0.1, z + LAYER * 4)
        local shutter = x + side * 0.385
        plate(builder, ROOF, 3, light, shutter - 0.085, low - 0.03, shutter + 0.085, high + 0.04, z + LAYER)
        for slat = 0, 4 do
            plate(builder, ROOF, slat % 2 == 0 and 1 or 2, light, shutter - 0.065, low + 0.01 + slat * 0.155, shutter + 0.065, low + 0.14 + slat * 0.155, z + LAYER * 2)
        end
    end
    local box = z + 0.17
    plate(builder, WALL, 3, light, x - 0.31, low - 0.2, x + 0.31, low - 0.02, box)
    plate(builder, WALL, 2, light, x - 0.28, low - 0.17, x + 0.28, low - 0.05, box + LAYER)
    for flower = 0, 6 do
        local fx, tall = x - 0.27 + flower * 0.09, 0.07 + 0.08 * chance(x, flower, 41)
        painted(builder, LEAVES, 1 + flower % 2, light, { { fx - 0.06, low - 0.04, box - 0.02 }, { fx + 0.06, low - 0.04, box - 0.02 }, { fx, low + tall, box - 0.02 } })
        if flower % 2 == 0 then
            plate(builder, BLOOM, 1 + (flower / 2) % 2, light, fx - 0.035, low + tall - 0.05, fx + 0.035, low + tall + 0.02, box + LAYER)
        end
    end
end

local function walls(builder, house, front, ground)
    local x0, x1, eave = house.x0 + 0.06, house.x1 + 0.94, ground + size(house)
    for x = house.x0, house.x1 do
        local left, right = math.max(x, x0), math.min(x + 1, x1)
        local light = builder:light(x + 0.5, ground + 0.8, front + 0.3)
        textured(builder, ROCK, light, left - 0.02, ground, front + 0.05, right + 0.02, ground + FOOTING, front + 0.03, 0, 0.1, 1, 0.3)
        plate(builder, WALL, 0, light, left, ground + FOOTING, right, eave, front)
        -- The roof's shadow, and the foot of the wall where rain has splashed it.
        plate(builder, WALL, 1, light, left, eave - 0.3, right, eave, front + LAYER / 2)
        plate(builder, WALL, 1, light, left, ground + FOOTING, right, ground + FOOTING + 0.07, front + LAYER / 2)
        if x ~= house.door then window(builder, light, x + (not house.door and 0.5 or x < house.door and 0.46 or 0.54), ground, front + LAYER) end
        for storey = 2, house.storeys do window(builder, light, x + 0.5, ground + UPPER_STOREY * (storey - 1) + 0.12, front + LAYER) end
    end
    local light = builder:light((x0 + x1) / 2, ground + 0.8, front + 0.3)
    local posts = { x0 + 0.05, x1 - 0.05 }
    if house.door then posts[3], posts[4] = house.door - 0.06, house.door + 1.06 end
    for _, x in ipairs(posts) do beam(builder, light, x, ground + FOOTING, x, eave, front + LAYER * 2, 0.1) end
    for storey = 2, house.storeys do
        local y = ground + STOREY + UPPER_STOREY * (storey - 2) - 0.12
        beam(builder, light, x0, y, x1, y, front + LAYER * 3, 0.13)
    end
    beam(builder, light, x0, eave - 0.06, x1, eave - 0.06, front + LAYER * 4, 0.12)
end

local function door(builder, house, front, ground)
    local x, z = house.door, front + 0.05
    local light = builder:light(x + 0.5, ground + 0.5, front + 0.5)
    textured(builder, builder.atlas.cutout_slots[DOOR], light, x + 0.02, ground + 0.07, z, x + 0.98, ground + 0.07 + HERO * 0.97, z, 0, 0, 1, 1)
    local y, z1 = ground + 0.08, front + 0.42
    textured(builder, ROCK, scaled(light, 1.12), x + 0.06, y, z1, x + 0.94, y, front, 0.05, 0.1, 0.85, 0.4)
    textured(builder, ROCK_SHADE, light, x + 0.06, ground, z1, x + 0.94, y, z1, 0.05, 0.4, 0.85, 0.5)
end

-- Courses of pantiles from an eave up to a ridge, each lying over the one below it.
local function roof(builder, house, front, ground)
    local left, right = house.x0 + 0.06 - VERGE, house.x1 + 0.94 + VERGE
    local eave_height, depth = size(house)
    local half = depth / 2
    local slope = RISE / half
    local eave_z, eave_y = front + EAVE, ground + eave_height - EAVE * slope
    local ridge_z, ridge_y = front - half, ground + eave_height + RISE
    local tiles = math.floor((right - left) * 4 + 0.5)
    local width = (right - left) / tiles
    for course = 0, COURSES - 1 do
        local a, b = course / COURSES, (course + 1) / COURSES
        local za, zb = eave_z + (ridge_z - eave_z) * a, eave_z + (ridge_z - eave_z) * b
        local ya, yb = eave_y + (ridge_y - eave_y) * a, eave_y + (ridge_y - eave_y) * b
        for tile = 0, tiles - 1 do
            local x0 = left + tile * width
            local base = builder:light(x0 + width / 2, ya + 0.35, za + 0.1)
            local lit = scaled(base, 0.9 + 0.2 * chance(tile + house.x0, course + house.z, 31))
            -- A tile is a half round: its sunny flank, its crown and its far flank, then the seam.
            painted(builder, ROOF, 3, lit, { { x0, ya + 0.02, za }, { x0 + width, ya + 0.02, za }, { x0 + width, yb + 0.02, zb }, { x0, yb + 0.02, zb } })
            for part, look in ipairs({ { 0.08, 0.42, 1, 0.05 }, { 0.42, 0.68, chance(tile, course + house.x0, 32) > 0.75 and 1 or 2, 0.07 }, { 0.68, 0.92, 2, 0.05 } }) do
                painted(builder, ROOF, look[3], part == 3 and scaled(lit, 0.85) or lit, { { x0 + width * look[1], ya + look[4] + 0.03, za + 0.01 }, { x0 + width * look[2], ya + look[4] + 0.03, za + 0.01 },
                    { x0 + width * look[2], yb + look[4], zb }, { x0 + width * look[1], yb + look[4], zb } })
            end
            plate(builder, ROOF, 3, lit, x0, ya - 0.05, x0 + width, ya + 0.03, za + 0.005)
        end
    end
    painted(builder, ROOF, 2, scaled(builder:light((left + right) / 2, ridge_y + 0.2, ridge_z), 0.8), { { left, ridge_y, ridge_z }, { right, ridge_y, ridge_z },
        { right, eave_y, front - depth - EAVE }, { left, eave_y, front - depth - EAVE } })
    -- Ridge tiles, end to end.
    local light = builder:light((left + right) / 2, ridge_y + 0.3, ridge_z)
    local caps = math.floor((right - left) / 0.34 + 0.5)
    for cap = 0, caps - 1 do
        local x0, x1 = left - 0.04 + cap * (right - left + 0.08) / caps, left - 0.04 + (cap + 1) * (right - left + 0.08) / caps
        plate(builder, ROOF, 3, light, x0, ridge_y - 0.05, x1, ridge_y + 0.16, ridge_z + 0.04)
        plate(builder, ROOF, 1, light, x0 + 0.025, ridge_y + 0.0, x1 - 0.02, ridge_y + 0.14, ridge_z + 0.04 + LAYER)
    end
    -- Boards along both verges.
    for _, x in ipairs({ left - 0.05, right - 0.03 }) do
        painted(builder, WALL, 3, light, { { x, eave_y - 0.08, eave_z + 0.02 }, { x + 0.08, eave_y - 0.08, eave_z + 0.02 }, { x + 0.08, ridge_y + 0.1, ridge_z + 0.02 }, { x, ridge_y + 0.1, ridge_z + 0.02 } })
        painted(builder, WALL, 2, light, { { x + 0.02, eave_y - 0.05, eave_z + 0.03 }, { x + 0.06, eave_y - 0.05, eave_z + 0.03 }, { x + 0.06, ridge_y + 0.1, ridge_z + 0.03 }, { x + 0.02, ridge_y + 0.1, ridge_z + 0.03 } })
    end
    return eave_y, slope
end

-- A half-timbered gable over the front wall, its own small roof running back into the great one.
local function gable(builder, house, x, front, ground, slope)
    local eave_height = size(house)
    local z, base = front + GABLE.out, ground + eave_height - 0.12
    local top, half = base + GABLE.rise, GABLE.half
    local light = builder:light(x, base + 0.5, z + 0.3)
    -- Where a point at a height meets the great roof.
    local function back(y) return front - math.max(0, y - ground - eave_height) / slope - 0.05 end
    for _, side in ipairs({ -1, 1 }) do
        local lit = side < 0 and scaled(light, 1.1) or scaled(light, 0.72)
        local steps = 4
        for step = 0, steps - 1 do
            local a, b = step / steps, (step + 1) / steps
            local function at(part, forward)
                local y = base - 0.06 + (GABLE.rise + 0.14) * part
                return { x + side * (half + 0.12) * (1 - part), y, forward and z + 0.1 or back(y) }
            end
            painted(builder, ROOF, step % 2 == 0 and 1 or 2, lit, { at(a, true), at(b, true), at(b, false), at(a, false) })
        end
    end
    painted(builder, WALL, 0, light, { { x - half, base, z }, { x + half, base, z }, { x, top, z } })
    local z1 = z + LAYER
    beam(builder, light, x, base, x, top - 0.1, z1, 0.09)
    beam(builder, light, x - half * 0.55, base, x - 0.02, base + GABLE.rise * 0.5, z1, 0.07)
    beam(builder, light, x + half * 0.55, base, x + 0.02, base + GABLE.rise * 0.5, z1, 0.07)
    beam(builder, light, x - half, base + 0.03, x + half, base + 0.03, z1 + LAYER * 2, 0.1)
    for _, side in ipairs({ -1, 1 }) do beam(builder, light, x + side * (half + 0.1), base - 0.05, x, top + 0.06, z + 0.11, 0.13) end
end

-- FFA's own picture of the trade, on a framed board that stands on the eave.
local function sign(builder, house, front, ground)
    local eave_height = size(house)
    local x, y, z = house.door + 0.5, ground + eave_height - 0.02, front + EAVE + 0.06
    local light = builder:light(x, y + 0.6, z + 0.3)
    local half, tall = 0.5, HERO * 0.62
    plate(builder, WALL, 3, light, x - half - 0.06, y - 0.06, x + half + 0.06, y + tall + 0.06, z)
    textured(builder, house.sign, scaled(light, 1.1), x - half, y, z + LAYER, x + half, y + tall, z + LAYER, 0, 0, 1, 1)
end

local function chimney(builder, house, front, ground)
    local eave_height, depth = size(house)
    local x, z = house.x1 + 0.28, front - depth / 2 + 0.3
    local low, high = ground + eave_height + RISE * 0.55, ground + eave_height + RISE + 0.72
    local light = builder:light(x, high, z + 0.2)
    textured(builder, ROCK, light, x - 0.2, low, z, x + 0.2, high, z, 0, 0, 0.8, 1)
    plate(builder, ROCK_SHADE, 3, light, x - 0.26, high - 0.05, x + 0.26, high + 0.1, z + 0.05)
    textured(builder, ROCK, scaled(light, 1.1), x - 0.24, high + 0.1, z + 0.05, x + 0.24, high + 0.1, z - 0.36, 0, 0, 1, 0.7)
    painted(builder, ROCK_SHADE, 3, light, { { x - 0.12, high + 0.11, z - 0.05 }, { x + 0.12, high + 0.11, z - 0.05 }, { x + 0.12, high + 0.11, z - 0.27 }, { x - 0.12, high + 0.11, z - 0.27 } })
end

function StageTown.townhouse(builder, house)
    local front, ground = house.z + 1 - INSET, house.area.level
    walls(builder, house, front, ground)
    if house.door then door(builder, house, front, ground) end
    local _, slope = roof(builder, house, front, ground)
    for _, x in ipairs(house.gables) do
        gable(builder, house, x + (x == house.x0 and 0.62 or x == house.x1 and 0.38 or 0.5), front, ground, slope)
    end
    if house.sign then sign(builder, house, front, ground) end
    chimney(builder, house, front, ground)
end

-- A town's well as FFA draws it, in its picture's own colours: courses of dressed stone, their joints dark, a broad pale rim and a black mouth with a glint of water.
function StageTown.townwell(builder, well)
    local x, z, ground, sides, courses, high = well.x + 0.5, well.z + 0.52, well.y, 24, 3, 0.2
    local light = builder:light(x, ground + 0.4, z + 0.6)
    local function at(angle, radius, up) return { x + math.cos(angle) * radius, ground + up, z + math.sin(angle) * radius * 0.94 } end
    local function round(radius, up, id, number, from, to)
        local points = {}
        for step = 0, sides do points[#points + 1] = at((from or 0) + ((to or 2 * math.pi) - (from or 0)) * step / sides, radius, up) end
        painted(builder, id, number, light, points)
    end
    -- Only the half toward the camera is seen.
    for step = 0, sides - 1 do
        local a, b = step * math.pi / sides, (step + 1) * math.pi / sides
        painted(builder, WELL, 3, light, { at(a, 0.45, 0), at(b, 0.45, 0), at(b, 0.45, courses * high), at(a, 0.45, courses * high) })
    end
    local stones = 6
    for course = 0, courses - 1 do
        for stone = -1, stones do
            local from, to = (stone + course % 2 * 0.5) * math.pi / stones + 0.035, (stone + 1 + course % 2 * 0.5) * math.pi / stones - 0.035
            from, to = math.max(0, from), math.min(math.pi, to)
            local number = (stone * 3 + course * 5 + well.x) % 4 == 0 and 2 or 1
            for part = 0, 2 do
                local a, b = from + (to - from) * part / 3, from + (to - from) * (part + 1) / 3
                if b > a then painted(builder, WELL, number, light, { at(a, 0.462, course * high + 0.025), at(b, 0.462, course * high + 0.025), at(b, 0.462, (course + 1) * high - 0.01), at(a, 0.462, (course + 1) * high - 0.01) }) end
            end
        end
    end
    local rim = courses * high
    round(0.5, rim, WELL, 3); round(0.475, rim + 0.01, WELL, 0); round(0.35, rim + 0.02, WELL, 3)
    for joint = 0, 8 do
        local angle = joint * 2 * math.pi / 9 + 0.2
        painted(builder, WELL, 2, light, { at(angle - 0.02, 0.36, rim + 0.02), at(angle - 0.02, 0.47, rim + 0.02), at(angle + 0.02, 0.47, rim + 0.02), at(angle + 0.02, 0.36, rim + 0.02) })
    end
    for _, glint in ipairs({ { -0.14, 0.05 }, { 0.06, 0.1 } }) do
        painted(builder, StageTown.WATER, 1, light, { { x + glint[1] - glint[2], ground + rim + 0.03, z - 0.1 }, { x + glint[1] + glint[2], ground + rim + 0.03, z - 0.1 },
            { x + glint[1] + glint[2] * 0.6, ground + rim + 0.03, z - 0.17 }, { x + glint[1] - glint[2] * 0.6, ground + rim + 0.03, z - 0.17 } })
    end
end

-- A cooper's barrel: staves between iron hoops, under a lid.
function StageTown.barrel(builder, barrel)
    local x, z, ground = barrel.x + 0.5, barrel.z + 0.52, barrel.y
    local light = builder:light(x, ground + 0.5, z + 0.5)
    local rings = { { 0.33, 0 }, { 0.41, 0.3 }, { 0.42, 0.55 }, { 0.36, 0.95 } }
    local sides = 10
    for step = 0, sides - 1 do
        local a, b = step * math.pi / sides, (step + 1) * math.pi / sides
        local number = step % 2 == 0 and 1 or 2
        local function at(ring, angle, grow)
            return { x - math.cos(angle) * (ring[1] + grow), ground + ring[2], z + math.sin(angle) * (ring[1] + grow) }
        end
        for index = 1, #rings - 1 do
            painted(builder, WALL, number, light, { at(rings[index], a, 0), at(rings[index], b, 0), at(rings[index + 1], b, 0), at(rings[index + 1], a, 0) })
        end
        for _, hoop in ipairs({ { 0.37, 0.12 }, { 0.4, 0.74 } }) do
            painted(builder, WALL, 3, light, { at(hoop, a, 0.02), at(hoop, b, 0.02), at({ hoop[1], hoop[2] + 0.09 }, b, 0.02), at({ hoop[1], hoop[2] + 0.09 }, a, 0.02) })
        end
    end
    local function lid(radius, height, id, number)
        local points = {}
        for step = 0, 15 do points[#points + 1] = { x + math.cos(step * math.pi / 8) * radius, ground + height, z + math.sin(step * math.pi / 8) * radius } end
        painted(builder, id, number, light, points)
    end
    lid(0.37, 0.95, WALL, 3)
    lid(0.31, 0.96, WALL, 1)
    for _, across in ipairs({ -0.1, 0.1 }) do
        painted(builder, WALL, 3, light, { { x + across - 0.012, ground + 0.97, z + 0.28 }, { x + across + 0.012, ground + 0.97, z + 0.28 }, { x + across + 0.012, ground + 0.97, z - 0.28 }, { x + across - 0.012, ground + 0.97, z - 0.28 } })
    end
end
StageTown.WATER = 0x17

-- A bed of flowering plants along a street, joined to the one beside it: thick leaves, FFA's shrub, with blossoms standing over them.
local FLOWERS, BLOSSOMS, PETALS = 0x4A, 5, 5
local HEDGE = { high = 0.4, front = 0.84, back = 0.16, end_gap = 0.08 }
function StageTown.hedge(builder, plant, vertices)
    local stage, ground = builder.stage, plant.y
    local function joined(x, z)
        local other = stage.plant_cells[stage.key(x, z)]
        return other and other.kind == "hedge"
    end
    local x0 = plant.x + (joined(plant.x - 1, plant.z) and 0 or HEDGE.end_gap)
    local x1 = plant.x + 1 - (joined(plant.x + 1, plant.z) and 0 or HEDGE.end_gap)
    local south, north = joined(plant.x, plant.z + 1), joined(plant.x, plant.z - 1)
    local z0, z1 = plant.z + (north and 0 or HEDGE.back), plant.z + (south and 1 or HEDGE.front)
    local sunny, dark = builder.atlas.light_slots[LEAVES], LEAVES
    local light = builder:light(plant.x + 0.5, ground + HEDGE.high + 0.1, plant.z + 0.6)
    local columns, rows = 4, 4
    local function height(x, z) return ground + HEDGE.high + 0.07 * chance(math.floor(x * 8 + 0.5), math.floor(z * 8 + 0.5), 51) end
    local function corner(x, z) return { x, height(x, z), z, 0.2 + (x - plant.x) * 0.6, 0.25 + (z - plant.z) * 0.5 } end
    for column = 0, columns - 1 do
        local a, b = x0 + (x1 - x0) * column / columns, x0 + (x1 - x0) * (column + 1) / columns
        for row = 0, rows - 1 do
            local c, d = z0 + (z1 - z0) * row / rows, z0 + (z1 - z0) * (row + 1) / rows
            polygon(builder, chance(plant.x * 4 + column, plant.z * 4 + row, 54) > 0.45 and dark or sunny, scaled(light, 0.92 + 0.2 * chance(plant.x * 4 + column, plant.z * 4 + row, 52)), { corner(a, d), corner(b, d), corner(b, c), corner(a, c) }, vertices)
        end
        if not south then
            local lit = scaled(light, 0.85 + 0.15 * chance(plant.x * 4 + column, plant.z, 53))
            local left, right = corner(a, z1), corner(b, z1)
            polygon(builder, dark, lit, { { a, ground, z1 + 0.05, left[4], 0.9 }, { b, ground, z1 + 0.05, right[4], 0.9 },
                { b, right[2], z1, right[4], 0.45 }, { a, left[2], z1, left[4], 0.45 } }, vertices)
        end
    end
    for bloom = 0, BLOSSOMS - 1 do
        local function random(salt) return chance(plant.x * 5 + bloom, plant.z, salt) end
        local x = x0 + (x1 - x0) * (bloom + 0.15 + 0.7 * random(55)) / BLOSSOMS
        local z = z0 + (z1 - z0) * ((bloom * 2 % BLOSSOMS) + 0.2 + 0.6 * random(56)) / BLOSSOMS
        local y, radius, pale = ground + HEDGE.high + 0.12 + 0.07 * random(57), 0.12 + 0.03 * random(58), random(59) > 0.6
        for petal = 0, PETALS - 1 do
            local a, b = random(60) + petal * 2 * math.pi / PETALS, random(60) + (petal + 0.86) * 2 * math.pi / PETALS
            painted(builder, FLOWERS, pale and 0 or 1, light, { { x, y, z }, { x + math.cos(a) * radius, y + 0.035, z + math.sin(a) * radius },
                { x + math.cos((a + b) / 2) * radius * 1.25, y + 0.03, z + math.sin((a + b) / 2) * radius * 1.25 },
                { x + math.cos(b) * radius, y + 0.035, z + math.sin(b) * radius } }, vertices)
        end
        painted(builder, FLOWERS, pale and 1 or 2, light, { { x - 0.04, y + 0.045, z + 0.04 }, { x + 0.04, y + 0.045, z + 0.04 },
            { x + 0.04, y + 0.045, z - 0.04 }, { x - 0.04, y + 0.045, z - 0.04 } }, vertices)
    end
end

return StageTown
