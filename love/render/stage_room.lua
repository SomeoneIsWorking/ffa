-- The walls of a hand-designed room (the `walls` record): thick stone walls, high at the back, coming down along the
-- sides to a low near one, so the room is looked into. The stones show on the faces alone; the tops are one course of
-- broad pale capstones, so that top and face never read as two walls.
local StageModels = require("love.render.stage_models")

local StageRoom = {}

-- The picture whose slots carry the stone's colours, light to dark.
local STONE = 0x28
local LOW, SOLE = 0.42, 0.22
local LAYER, JOINT, RIM = 0.012, 0.03, 0.06
-- A course of the face, and its blocks' length.
local COURSE, BLOCK = 0.48, 0.96
local CAP_LIGHT, OPEN = 0.92, 2.6
-- How deep the ground is that the room stands on.
StageRoom.SOLE = SOLE

local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

local function plate(builder, number, light, x0, y0, x1, y1, z)
    painted(builder, STONE, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

-- A face of coursed blocks between two heights, each course breaking the joints of the one below it.
local function face(builder, x0, x1, low, high, z, reach)
    plate(builder, 3, { 1, 1, 1 }, x0, low, x1, high, z)
    local courses = math.max(1, math.floor((high - low) / COURSE + 0.5))
    local tall = (high - low) / courses
    for course = 0, courses - 1 do
        local y0, y1 = low + course * tall + JOINT / 2, low + (course + 1) * tall - JOINT / 2
        local start = x0 - (course % 2) * BLOCK / 2
        for index = 0, math.ceil((x1 - start) / BLOCK) - 1 do
            local a, b = math.max(x0, start + index * BLOCK) + JOINT / 2, math.min(x1, start + (index + 1) * BLOCK) - JOINT / 2
            if b - a > JOINT * 2 then
                local key = math.floor(a * 16 + 0.5)
                local light = scaled(builder:light((a + b) / 2, (y0 + y1) / 2, z + reach), 0.94 + 0.2 * chance(key, course, 71))
                plate(builder, 2, light, a, y0, b, y1, z + LAYER)
                -- Light on the block's upper edge, and a chip out of some.
                plate(builder, 1, light, a, y1 - 0.045, b, y1, z + LAYER * 2)
                if chance(key, course, 72) > 0.6 then
                    local at = a + (b - a) * (0.2 + 0.5 * chance(key, course, 73))
                    plate(builder, 3, light, at, y0 + tall * 0.3, at + 0.12, y0 + tall * 0.3 + 0.045, z + LAYER * 2)
                end
            end
        end
    end
end

-- A run of the wall's top from (x0, z0) to (x1, z1), `north` high at its far edge and `south` at its near one, in
-- `slabs` capstones. `along` is the way the run goes, and `ends` says which of its two ends have a rim.
local function cap(builder, x0, x1, z0, z1, north, south, slabs, along, first, last)
    local function height(z) return north + (south - north) * (z - z0) / (z1 - z0) end
    local function lie(number, light, a, b, c, d, lift)
        painted(builder, STONE, number, light, { { a, height(d) + lift, d }, { b, height(d) + lift, d }, { b, height(c) + lift, c }, { a, height(c) + lift, c } })
    end
    lie(3, { 1, 1, 1 }, x0, x1, z0, z1, 0)
    local across = along == "x"
    local from, to = across and x0 or z0, across and x1 or z1
    if first then from = from + RIM - JOINT / 2 end
    if last then to = to - RIM + JOINT / 2 end
    local long = (to - from) / slabs
    for slab = 0, slabs - 1 do
        local a, b = from + slab * long + JOINT / 2, from + (slab + 1) * long - JOINT / 2
        local c, d = (across and z0 or x0) + RIM, (across and z1 or x1) - RIM
        if not across then a, b, c, d = c, d, a, b end
        local light = scaled(builder:light((a + b) / 2, OPEN, (c + d) / 2), CAP_LIGHT * (0.94 + 0.1 * chance(math.floor(a * 8), math.floor(c * 8), 74)))
        lie(1, light, a, b, c, d, LAYER)
        -- Worn pale along the edge toward the light.
        lie(1, scaled(light, 1.18), a, b, c, c + 0.035, LAYER * 2)
    end
end

function StageRoom.walls(builder, room)
    local x0, x1, z0, z1, high = room.x, room.x1 + 1, room.z, room.z1 + 1, room.height
    local inner0, inner1, back, front = x0 + 1, x1 - 1, z0 + 1, z1 - 1
    face(builder, inner0, inner1, 0, high, back, 0.6)
    cap(builder, x0, x1, z0, back, high, high, 7, "x", true, true)
    cap(builder, x0, inner0, back, front, high, LOW, 5, "z")
    cap(builder, inner1, x1, back, front, high, LOW, 5, "z")
    -- The near wall stands wherever the plan has no way out.
    local from
    for x = x0, x1 do
        local solid = x < x1 and builder.stage:area_at(x, front).kind ~= "walk"
        if solid and not from then from = x end
        if from and not solid then
            cap(builder, from, x, front, z1, LOW, LOW, math.max(1, math.floor((x - from) / 1.4 + 0.5)), "x", true, true)
            face(builder, from, x, -SOLE, LOW, z1, 0.4)
            from = nil
        end
    end
end

return StageRoom
