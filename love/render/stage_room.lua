-- The walls of a hand-designed room (the `walls` record). They are thick, but their tops are dark masonry that sinks
-- into the dark round the room, with only the timber along the inner edge catching the light; what is looked at is the
-- far wall, tall and warm: plaster between timbers in a village house, logs in a hut, on a foot of stone.
local StageModels = require("love.render.stage_models")

local StageRoom = {}

-- Pictures whose slots carry the colours: stone, wood and whitewash, a hut's logs.
local STONE, WOOD, LOG = 0x28, 0x17, 0x63
local LOW, SOLE, FOOT = 0.42, 0.22, 0.42
local LAYER, JOINT, RIM = 0.012, 0.03, 0.17
local LOG_HIGH, OPEN = 0.36, 3.2
-- What hangs on the far wall and hides a post behind it.
local HANGS = { window = true, shelf = true, arms = true, shutter = true }
-- How deep the ground is that the room stands on.
StageRoom.SOLE = SOLE

local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

-- Coursed blocks between two heights of a face, breaking joints.
local function blocks(builder, x0, x1, low, high, courses, z, reach, bright)
    plate(builder, STONE, 3, { 1, 1, 1 }, x0, low, x1, high, z)
    local tall = (high - low) / courses
    for course = 0, courses - 1 do
        local y0, y1, x = low + course * tall + JOINT / 2, low + (course + 1) * tall - JOINT / 2, x0
        while x < x1 - 0.01 do
            local to = math.min(x1, x + 0.42 + 0.3 * chance(math.floor(x * 16 + 0.5), course, 71))
            if x1 - to < 0.25 then to = x1 end
            local light = scaled(builder:light((x + to) / 2, (y0 + y1) / 2, z + reach), bright * (0.92 + 0.24 * chance(math.floor(x * 16 + 0.5), course, 72)))
            plate(builder, STONE, 2, light, x + JOINT / 2, y0, to - JOINT / 2, y1, z + LAYER)
            plate(builder, STONE, 1, scaled(light, 0.85), x + JOINT / 2, y1 - 0.035, to - JOINT / 2, y1, z + LAYER * 2)
            x = to
        end
    end
end

-- A squared timber on a face.
local function timber(builder, light, x0, y0, x1, y1, z)
    plate(builder, WOOD, 3, light, x0, y0, x1, y1, z)
    plate(builder, WOOD, 2, light, x0 + 0.02, y0 + 0.02, x1 - 0.02, y1 - 0.02, z + LAYER)
    if x1 - x0 > y1 - y0 then plate(builder, WOOD, 1, light, x0 + 0.02, y1 - 0.055, x1 - 0.02, y1 - 0.02, z + LAYER * 2)
    else plate(builder, WOOD, 1, light, x0 + 0.02, y0 + 0.02, x0 + 0.055, y1 - 0.02, z + LAYER * 2) end
end

local function brace(builder, light, ax, ay, bx, by, z)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    for ring, thick in ipairs({ 0.15, 0.11 }) do
        local nx, ny = -dy / length * thick / 2, dx / length * thick / 2
        painted(builder, WOOD, 4 - ring, light, { { ax - nx, ay - ny, z + ring * LAYER }, { bx - nx, by - ny, z + ring * LAYER },
            { bx + nx, by + ny, z + ring * LAYER }, { ax + nx, ay + ny, z + ring * LAYER } })
    end
end

-- Whitewash between timbers, darker under the beam.
local function plaster(builder, room, left, right, z)
    local high = room.height
    local function lime(x, y) return scaled(builder:light(math.max(left + 0.6, math.min(right - 0.6, x)), y, z + 0.6), 1.2) end
    for step = 0, (right - left) * 2 - 1 do
        local x0, x1 = left + step / 2, left + (step + 1) / 2
        plate(builder, WOOD, 0, lime((x0 + x1) / 2, 1.4), x0, FOOT, x1, high, z)
    end
    local light = builder:light((left + right) / 2, 1.5, z + 0.6)
    plate(builder, WOOD, 1, light, left, high - 0.4, right, high - 0.2, z + LAYER)
    for x = left, right, 2 do
        local hidden = false
        for _, thing in ipairs(builder.stage.things) do
            hidden = hidden or HANGS[thing.kind] and thing.z == room.z and thing.x < x and x < thing.x + thing.width
        end
        timber(builder, light, math.max(left, x - 0.1), hidden and 2.08 or FOOT, math.min(right, x + 0.1), high - 0.2, z + LAYER * 2)
    end
    timber(builder, light, left, high - 0.2, right, high, z + LAYER * 4)
    brace(builder, light, left + 0.1, high - 0.95, left + 0.8, high - 0.2, z + LAYER)
    brace(builder, light, right - 0.8, high - 0.2, right - 0.1, high - 0.95, z + LAYER)
    timber(builder, light, left, FOOT - 0.02, right, FOOT + 0.11, z + 0.05)
end

-- Round logs lying one on another, their upper sides to the light.
local function logs(builder, room, left, right, z)
    local count = math.floor((room.height - FOOT) / LOG_HIGH + 0.5)
    local tall = (room.height - FOOT) / count
    for x = left, right - 1 do
        for log = 0, count - 1 do
            local y = FOOT + log * tall
            local light = scaled(builder:light(math.max(left + 0.6, math.min(right - 0.6, x + 0.5)), y, z + 0.6), 0.9 + 0.12 * chance(log, 3, 60))
            for _, band in ipairs({ { 0, 0.14, 3 }, { 0.14, 0.46, 2 }, { 0.46, 0.9, 1 }, { 0.9, 1, 2 } }) do
                plate(builder, LOG, band[3], light, x, y + band[1] * tall, x + 1, y + band[2] * tall, z)
            end
            if chance(x, log, 61) > 0.4 then
                local at = x + 0.1 + 0.5 * chance(x, log, 62)
                plate(builder, LOG, 2, light, at, y + 0.62 * tall, at + 0.3, y + 0.72 * tall, z + LAYER)
            end
        end
    end
end

-- A run of the walls' top, `north` high at its far edge and `south` at its near one. `inner` is the side the room is
-- on: a timber lies along it, and behind the timber is the wall's dark core.
local function top(builder, x0, x1, z0, z1, north, south, inner)
    local function height(z) return north + (south - north) * (z - z0) / (z1 - z0) end
    local function lie(id, number, light, a, b, c, d, lift)
        painted(builder, id, number, light, { { a, height(d) + lift, d }, { b, height(d) + lift, d }, { b, height(c) + lift, c }, { a, height(c) + lift, c } })
    end
    lie(STONE, 3, { 0.72, 0.68, 0.7 }, x0, x1, z0, z1, 0)
    -- Rubble in the core, hardly seen.
    for z = 0, math.floor((z1 - z0) * 3 + 0.5) - 1 do
        local x = x0 + 0.02 - 0.3 * (z % 2)
        while x < x1 do
            local wide = 0.4 + 0.35 * chance(math.floor(x * 16 + 0.5), math.floor((z0 + z / 3) * 16 + 0.5), 75)
            local a, b = math.max(x0, x), math.min(x1, x + wide - 0.05)
            local shade = 0.33 + 0.08 * chance(math.floor(x * 16), math.floor(z0 * 16) + z, 76)
            if b - a > 0.06 then lie(STONE, 2, { shade, shade * 0.95, shade }, a, b, z0 + z / 3 + 0.03, math.min(z1, z0 + (z + 1) / 3 - 0.02), LAYER) end
            x = x + wide
        end
    end
    local a, b, c, d = x0, x1, z0, z1
    if inner == "south" then c = z1 - RIM elseif inner == "north" then d = z0 + RIM elseif inner == "east" then a = x1 - RIM elseif inner == "west" then b = x0 + RIM else return end
    local light = builder:light((a + b) / 2, OPEN, (c + d) / 2)
    lie(WOOD, 3, light, a, b, c, d, LAYER * 2)
    if inner == "south" or inner == "north" then
        lie(WOOD, 2, light, a, b, c + 0.03, d - 0.03, LAYER * 3)
        lie(WOOD, 1, light, a, b, c + 0.03, c + 0.07, LAYER * 4)
    else
        lie(WOOD, 2, light, a + 0.03, b - 0.03, c, d, LAYER * 3)
        lie(WOOD, 1, light, a + 0.03, a + 0.07, c, d, LAYER * 4)
    end
end

-- The timber beside a way out, lying on the near wall's end and standing down its face.
local function jamb(builder, x0, x1, z0, z1)
    local light = builder:light((x0 + x1) / 2, OPEN, (z0 + z1) / 2)
    for ring, number in ipairs({ 3, 2 }) do
        local inset, y = (ring - 1) * 0.03, LOW + LAYER * (4 + ring)
        painted(builder, WOOD, number, light, { { x0 + inset, y, z1 }, { x1 - inset, y, z1 }, { x1 - inset, y, z0 + inset }, { x0 + inset, y, z0 + inset } })
    end
    timber(builder, scaled(light, 0.7), x0, -SOLE, x1, LOW, z1 + LAYER * 3)
end

function StageRoom.walls(builder, room)
    local x0, x1, z0, z1, high = room.x, room.x1 + 1, room.z, room.z1 + 1, room.height
    local inner0, inner1, back, front = x0 + 1, x1 - 1, z0 + 1, z1 - 1
    if room.kind == "log" then logs(builder, room, inner0, inner1, back) else plaster(builder, room, inner0, inner1, back) end
    blocks(builder, inner0, inner1, 0, FOOT, 2, back + 0.04, 0.6, 1.1)
    top(builder, inner0 - RIM, inner1 + RIM, z0, back, high, high, "south")
    top(builder, x0, inner0 - RIM, z0, back, high, high, "none")
    top(builder, inner1 + RIM, x1, z0, back, high, high, "none")
    top(builder, x0, inner0, back, front, high, LOW, "east")
    top(builder, inner1, x1, back, front, high, LOW, "west")
    -- The near wall stands wherever the plan has no way out.
    local from
    for x = x0, x1 do
        local solid = x < x1 and builder.stage:area_at(x, front).kind ~= "walk"
        if solid and not from then from = x end
        if from and not solid then
            local a, b = math.max(from, inner0 - RIM), math.min(x, inner1 + RIM)
            if from < a then top(builder, from, a, front, z1, LOW, LOW, "none") end
            if x > b then top(builder, b, x, front, z1, LOW, LOW, "none") end
            top(builder, a, b, front, z1, LOW, LOW, "north")
            -- The doorway's jambs.
            if from > x0 then jamb(builder, from, from + RIM, front, z1) end
            if x < x1 then jamb(builder, x - RIM, x, front, z1) end
            blocks(builder, from, x, -SOLE, LOW, 2, z1, 0.4, 0.5)
            from = nil
        end
    end
end

return StageRoom
