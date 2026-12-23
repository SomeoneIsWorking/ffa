-- The walls of a hand-designed room (the `walls` record): FFA's brick frame, stood up. Its top runs round the room
-- one cell wide in FFA's own pictures, corner pieces and all, high at the back and down along the sides to a low near
-- wall, so the room is looked into. Under it stands the far wall's face, its stones as large as FFA draws them.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageRoom = {}

-- FFA's frame, from map $06's tileset: { first half, second half } of each side, and the corners.
local FAR, LEFT, RIGHT, NEAR = { 0x28, 0x04 }, { 0x10, 0x40 }, { 0x15, 0x45 }, { 0x51, 0x54 }
local CORNERS = { far_left = 0x06, far_right = 0x05, near_left = 0x50, near_right = 0x55 }
-- A picture upright is this high, for its pixels to be square on screen.
local PICTURE = Projection.UPRIGHT
local LOW, SOLE = 0.42, 0.22
local LAYER, EDGE = 0.012, 0.05
local TOP_LIGHT, FACE_LIGHT, OPEN = 1.3, 1.02, 2.6
-- How deep the ground is that the room stands on.
StageRoom.SOLE = SOLE

local polygon, painted, scaled = StageModels.polygon, StageModels.painted, StageModels.scaled

-- One cell of the frame's top, from height `north` at its far edge to `south` at its near one.
local function top(builder, id, x, z, north, south)
    -- Read over the whole frame, which lies in nothing's shade.
    local light = scaled(builder:light(x + 0.5, OPEN, z + 0.5), TOP_LIGHT)
    polygon(builder, id, light, { { x, south, z + 1, 0, 1 }, { x + 1, south, z + 1, 1, 1 }, { x + 1, north, z, 1, 0 }, { x, north, z, 0, 0 } })
end

-- A dark edge line lying on the frame's top.
local function edge(builder, x0, z0, y0, x1, z1, y1)
    painted(builder, FAR[2], 3, { 1, 1, 1 }, { { x0, y1 + LAYER, z1 }, { x1, y1 + LAYER, z1 }, { x1, y0 + LAYER, z0 }, { x0, y0 + LAYER, z0 } })
end

function StageRoom.walls(builder, room)
    local x0, x1, z0, z1, high = room.x, room.x1, room.z, room.z1, room.height
    local function half(pictures, at, from, to) return pictures[at < (from + to + 1) / 2 and 1 or 2] end
    -- The sides' height at a row's edge.
    local function side(z) return high + (LOW - high) * (z - z0 - 1) / (z1 - z0 - 1) end
    top(builder, CORNERS.far_left, x0, z0, high, high)
    top(builder, CORNERS.far_right, x1, z0, high, high)
    for x = x0 + 1, x1 - 1 do
        local id = half(FAR, x, x0, x1)
        top(builder, id, x, z0, high, high)
        -- The face, whole pictures from the floor up, in the shade of its own top.
        local y = 0
        while y < high do
            local to = math.min(high, y + PICTURE)
            local light = scaled(builder:light(x + 0.5, y + 0.8, z0 + 1.6), FACE_LIGHT)
            polygon(builder, id, light, { { x, y, z0 + 1, 0, 1 }, { x + 1, y, z0 + 1, 1, 1 }, { x + 1, to, z0 + 1, 1, 1 - (to - y) / PICTURE }, { x, to, z0 + 1, 0, 1 - (to - y) / PICTURE } })
            y = to
        end
        painted(builder, FAR[2], 3, { 1, 1, 1 }, { { x, high - 0.1, z0 + 1 + LAYER }, { x + 1, high - 0.1, z0 + 1 + LAYER }, { x + 1, high, z0 + 1 + LAYER }, { x, high, z0 + 1 + LAYER } })
    end
    for z = z0 + 1, z1 - 1 do
        top(builder, half(LEFT, z, z0, z1), x0, z, side(z), side(z + 1))
        top(builder, half(RIGHT, z, z0, z1), x1, z, side(z), side(z + 1))
        edge(builder, x0, z, side(z), x0 + EDGE, z + 1, side(z + 1))
        edge(builder, x0 + 1 - EDGE, z, side(z), x0 + 1, z + 1, side(z + 1))
        edge(builder, x1, z, side(z), x1 + EDGE, z + 1, side(z + 1))
        edge(builder, x1 + 1 - EDGE, z, side(z), x1 + 1, z + 1, side(z + 1))
    end
    for x = x0, x1 do
        if builder.stage:area_at(x, z1).kind ~= "walk" then
            local id = x == x0 and CORNERS.near_left or x == x1 and CORNERS.near_right or half(NEAR, x, x0, x1)
            top(builder, id, x, z1, LOW, LOW)
            -- Its outside, down to the ground the room stands on.
            local light = scaled(builder:light(x + 0.5, 0.2, z1 + 1.4), 0.8)
            polygon(builder, half(FAR, x, x0, x1), light, { { x, -SOLE, z1 + 1, 0, (LOW + SOLE) / PICTURE }, { x + 1, -SOLE, z1 + 1, 1, (LOW + SOLE) / PICTURE }, { x + 1, LOW, z1 + 1, 1, 0 }, { x, LOW, z1 + 1, 0, 0 } })
            for _, way in ipairs({ -1, 1 }) do
                local beside = builder.stage:area_at(x + way, z1)
                if beside and beside.kind == "walk" then
                    local at = way < 0 and x or x + 1 - EDGE
                    edge(builder, at, z1, LOW, at + EDGE, z1 + 1, LOW)
                end
            end
        end
    end
end

return StageRoom
