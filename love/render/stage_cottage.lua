-- A mountain village's cottage (`cottage` record), FFA's of map $0E: low walls of rough blocks with one small window to a
-- cell, a round-topped door, and a deep thatch that is hipped at both ends, shaggy at the hem and bound along its ridge.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageCottage = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local HERO = Projection.UPRIGHT
-- Brick; a picture map $00 never shows, whose slot carries the straw's colours; woodwork; the hearth's glow.
local BRICK, STRAW, WOOD, ROCK, GLOW = 0x55, 0x52, StageModels.PICTURES.wall, StageModels.PICTURES.rock, 0x5A
local DOOR = StageModels.PICTURES.door
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local WALL, RISE, INSET, SLACK, EAVE, HIP = 1.72, 1.7, 0.16, 0.45, 0.34, 0.75
local COURSES, STALKS = 7, 5

function StageCottage.top() return WALL + RISE end

function StageCottage.roof_height(behind, house)
    local depth = house.depth - SLACK
    local inside, half = behind - INSET, depth / 2
    if inside < -EAVE or inside > depth + EAVE then return nil end
    return WALL + RISE * (1 - math.abs(inside - half) / half)
end

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function walls(builder, house, front, ground)
    for x = house.x0, house.x1 do
        local left, right = math.max(x, house.x0 + 0.1), math.min(x + 1, house.x1 + 0.9)
        local light = builder:light(x + 0.5, ground + 0.8, front + 0.3)
        for course = 0, 1 do
            local y0, y1 = ground + course, math.min(ground + course + 1, ground + WALL + 0.1)
            polygon(builder, BRICK, course == 1 and scaled(light, 0.86) or light, { { left, y0, front, left - x, 1 }, { right, y0, front, right - x, 1 }, { right, y1, front, right - x, 1 - (y1 - y0) }, { left, y1, front, left - x, 1 - (y1 - y0) } })
        end
        -- A footing of field stones.
        polygon(builder, ROCK, light, { { left - 0.03, ground, front + 0.1, 0, 0.3 }, { right + 0.03, ground, front + 0.1, 1, 0.3 }, { right + 0.03, ground + 0.22, front + 0.02, 1, 0.1 }, { left - 0.03, ground + 0.22, front + 0.02, 0, 0.1 } })
        if x ~= house.door then
            local wx, y = x + 0.5, ground + 0.72
            plate(builder, WOOD, BLACK, light, wx - 0.27, y - 0.09, wx + 0.27, y + 0.66, front + 0.02)
            plate(builder, WOOD, LIGHT, light, wx - 0.24, y - 0.05, wx + 0.24, y + 0.62, front + 0.03)
            plate(builder, WOOD, BLACK, light, wx - 0.16, y + 0.04, wx + 0.16, y + 0.53, front + 0.04)
            plate(builder, GLOW, DARK, { 1, 1, 1 }, wx - 0.13, y + 0.08, wx + 0.13, y + 0.3, front + 0.045)
            plate(builder, WOOD, LIGHT, light, wx - 0.02, y + 0.04, wx + 0.02, y + 0.53, front + 0.05)
            plate(builder, WOOD, WHITE, light, wx - 0.31, y - 0.12, wx + 0.31, y - 0.03, front + 0.09)
        end
    end
    if house.door then
        local x, z = house.door, front + 0.07
        local light = builder:light(x + 0.5, ground + 0.5, front + 0.5)
        polygon(builder, builder.atlas.cutout_slots[DOOR], light, { { x + 0.02, ground + 0.04, z, 0, 1 }, { x + 0.98, ground + 0.04, z, 1, 1 },
            { x + 0.98, ground + 0.04 + HERO * 0.95, z, 1, 0 }, { x + 0.02, ground + 0.04 + HERO * 0.95, z, 0, 0 } })
        polygon(builder, ROCK, scaled(light, 1.1), { { x + 0.08, ground + 0.07, front + 0.42, 0.05, 0.4 }, { x + 0.92, ground + 0.07, front + 0.42, 0.85, 0.4 }, { x + 0.92, ground + 0.07, front, 0.85, 0.1 }, { x + 0.08, ground + 0.07, front, 0.05, 0.1 } })
    end
end

-- A slope that is only glanced at: straw in courses from its eave a-b up to its top d-c.
local function slope(builder, light, a, b, c, d)
    local function at(along, up)
        local point = {}
        for axis = 1, 3 do
            local low, high = a[axis] + (b[axis] - a[axis]) * along, d[axis] + (c[axis] - d[axis]) * along
            point[axis] = low + (high - low) * up
        end
        return point
    end
    local bundles = math.floor((math.abs(b[1] - a[1]) + math.abs(b[3] - a[3])) * STALKS + 0.5)
    for course = 0, COURSES - 1 do
        local low, high = course / COURSES, (course + 1) / COURSES
        for bundle = 0, bundles - 1 do
            local pick, x0, x1 = chance(bundle, course, 256), bundle / bundles, (bundle + 1) / bundles
            painted(builder, STRAW, pick > 0.6 and LIGHT or pick > 0.12 and DARK or BLACK, scaled(light, 0.9 + 0.2 * chance(bundle, course, 257)),
                { at(x0, low), at(x1, low), at(x1, high), at(x0, high) })
        end
        painted(builder, STRAW, BLACK, light, { at(0, low), at(1, low), at(1, low + 0.02), at(0, low + 0.02) })
    end
end

local function thatch(builder, house, front, ground)
    local depth = house.depth - SLACK
    local left, right = house.x0 + 0.1 - 0.3, house.x1 + 0.9 + 0.3
    local eave_z, ridge_z = front + EAVE, front - depth / 2
    local eave_y, ridge_y = ground + WALL - 0.2, ground + WALL + RISE
    -- A point of the front slope: how far up, and along from the west hip to the east; the thatch swells between eave and ridge.
    local function at(along, up, lift)
        local x0, x1 = left + HIP * up, right - HIP * up
        return x0 + (x1 - x0) * along, eave_y + (ridge_y - eave_y) * up + 0.16 * math.sin(up * math.pi) + (lift or 0), eave_z + (ridge_z - eave_z) * up + 0.08 * math.sin(up * math.pi)
    end
    local stalks = math.floor((right - left) * STALKS + 0.5)
    for course = 0, COURSES - 1 do
        local low, high = course / COURSES, (course + 1) / COURSES
        for stalk = 0, stalks - 1 do
            local a, b = stalk / stalks, (stalk + 1) / stalks
            local pick = chance(stalk + house.x0 * 7, course + house.z, 251)
            -- Each course hangs over the one below: its hem is ragged and throws a dark line.
            local hem = low - (0.1 + 0.5 * chance(stalk, course + house.x0, 252)) / COURSES
            local x0, y0, z0 = at(a, math.max(-0.05, hem), 0.05)
            local x1, y1, z1 = at(b, math.max(-0.05, hem), 0.05)
            local x2, y2, z2 = at(b, high)
            local x3, y3, z3 = at(a, high)
            local light = scaled(builder:light((x0 + x1) / 2, y0 + 0.4, z0 + 0.1), 0.88 + 0.22 * chance(stalk, course, 253))
            local number = pick > 0.86 and WHITE or pick > 0.3 and LIGHT or DARK
            painted(builder, STRAW, number, light, { { x0, y0, z0 }, { x1, y1, z1 }, { x2, y2, z2 }, { x3, y3, z3 } })
            painted(builder, STRAW, BLACK, light, { { x0, y0 - 0.055, z0 + 0.004 }, { x1, y1 - 0.055, z1 + 0.004 }, { x1, y1, z1 + 0.004 }, { x0, y0, z0 + 0.004 } })
            if pick < 0.5 then
                -- A darker straw between two bundles.
                painted(builder, STRAW, number == DARK and BLACK or DARK, light, { { x0, y0, z0 + 0.012 }, { x0 + 0.035, y0, z0 + 0.012 }, { x3 + 0.035, y3, z3 + 0.012 }, { x3, y3, z3 + 0.012 } })
            end
        end
    end
    -- The thick cut hem over the wall, stalk ends and shade.
    for stalk = 0, stalks - 1 do
        local x0, x1 = left + (right - left) * stalk / stalks, left + (right - left) * (stalk + 1) / stalks
        local light = builder:light((x0 + x1) / 2, eave_y, eave_z + 0.2)
        local down = 0.16 + 0.14 * chance(stalk, house.z, 254)
        plate(builder, STRAW, chance(stalk, house.x0, 255) > 0.5 and DARK or LIGHT, scaled(light, 0.8), x0, eave_y - down, x1, eave_y + 0.04, eave_z - 0.01)
        plate(builder, STRAW, BLACK, light, x0, eave_y - down - 0.05, x0 + 0.03, eave_y + 0.02, eave_z - 0.005)
    end
    -- The hips fall away west and east, and the back is one dark slope.
    local lit = builder:light((left + right) / 2, ridge_y + 0.2, ridge_z)
    local back = front - depth - EAVE
    local peak_w, peak_e = { left + HIP, ridge_y, ridge_z }, { right - HIP, ridge_y, ridge_z }
    local sw, se, nw, ne = { left, eave_y, eave_z }, { right, eave_y, eave_z }, { left, eave_y, back }, { right, eave_y, back }
    slope(builder, scaled(lit, 0.95), nw, sw, peak_w, peak_w)
    slope(builder, scaled(lit, 0.72), se, ne, peak_e, peak_e)
    slope(builder, scaled(lit, 0.68), ne, nw, peak_w, peak_e)
    -- The ridge roll, sewn down with crossed hazel rods.
    local west, east = left + HIP - 0.14, right - HIP + 0.14
    local pieces = math.floor((east - west) / 0.36 + 0.5)
    plate(builder, STRAW, BLACK, lit, west - 0.03, ridge_y - 0.24, east + 0.03, ridge_y + 0.2, ridge_z + 0.12)
    for piece = 0, pieces - 1 do
        local x0, x1 = west + (east - west) * piece / pieces, west + (east - west) * (piece + 1) / pieces
        plate(builder, STRAW, DARK, lit, x0, ridge_y - 0.2, x1 - 0.02, ridge_y - 0.02, ridge_z + 0.13)
        plate(builder, STRAW, LIGHT, lit, x0, ridge_y - 0.04, x1 - 0.02, ridge_y + 0.17, ridge_z + 0.13)
        painted(builder, WOOD, WHITE, lit, { { x0, ridge_y - 0.18, ridge_z + 0.14 }, { x0 + 0.05, ridge_y - 0.18, ridge_z + 0.14 }, { x1, ridge_y + 0.1, ridge_z + 0.14 }, { x1 - 0.05, ridge_y + 0.1, ridge_z + 0.14 } })
        painted(builder, WOOD, WHITE, lit, { { x1, ridge_y - 0.18, ridge_z + 0.14 }, { x1 - 0.05, ridge_y - 0.18, ridge_z + 0.14 }, { x0, ridge_y + 0.1, ridge_z + 0.14 }, { x0 + 0.05, ridge_y + 0.1, ridge_z + 0.14 } })
    end
end

-- The trade's sign, FFA's own picture on a board hung from the thatch over the door.
local function sign(builder, house, front, ground)
    local x, y, z = house.door + 0.5, ground + WALL + 0.12, front + EAVE + 0.1
    local light, half, tall = scaled(builder:light(x, y + 0.6, z + 0.3), 1.1), 0.5, HERO * 0.62
    plate(builder, WOOD, BLACK, light, x - half - 0.06, y - 0.06, x + half + 0.06, y + tall + 0.06, z)
    polygon(builder, house.sign, light, { { x - half, y, z + 0.012, 0, 1 }, { x + half, y, z + 0.012, 1, 1 }, { x + half, y + tall, z + 0.012, 1, 0 }, { x - half, y + tall, z + 0.012, 0, 0 } })
    for _, at in ipairs({ -0.36, 0.36 }) do plate(builder, WOOD, BLACK, light, x + at - 0.02, y + tall, x + at + 0.02, y + tall + 0.24, z - 0.005) end
end

function StageCottage.cottage(builder, house)
    local front, ground = house.z + 1 - INSET, house.area.level
    walls(builder, house, front, ground)
    thatch(builder, house, front, ground)
    if house.sign then sign(builder, house, front, ground) end
    -- A stub of a chimney in field stone, a step behind the ridge.
    local x, z = house.x1 - 0.35, front - house.depth / 2 + 0.05
    local low, high = ground + WALL + RISE - 0.3, ground + WALL + RISE + 0.55
    local light = builder:light(x, high, z + 0.2)
    polygon(builder, ROCK, light, { { x - 0.22, low, z, 0, 0.9 }, { x + 0.22, low, z, 0.8, 0.9 }, { x + 0.22, high, z, 0.8, 0.1 }, { x - 0.22, high, z, 0, 0.1 } })
    polygon(builder, ROCK, scaled(light, 1.1), { { x - 0.25, high, z + 0.02, 0, 0.7 }, { x + 0.25, high, z + 0.02, 1, 0.7 }, { x + 0.25, high, z - 0.38, 1, 0.1 }, { x - 0.25, high, z - 0.38, 0, 0.1 } })
    painted(builder, WOOD, BLACK, light, { { x - 0.12, high + 0.01, z - 0.08 }, { x + 0.12, high + 0.01, z - 0.08 }, { x + 0.12, high + 0.01, z - 0.28 }, { x - 0.12, high + 0.01, z - 0.28 } })
end

return StageCottage
