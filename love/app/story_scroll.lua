-- A script's room scroll, $E8-$EB (scrollRoom 01:44D8 at 4 pixels a tick): the picture slides to the
-- neighbour, or to the room $EF SetNextRoom named, with the player carried to the edge it comes in at.
-- No entry or exit script runs; the script that scrolled goes on in the new room.
local RoomLoad = require("love.app.room_load")

local StoryScroll = {}
StoryScroll.__index = StoryScroll

StoryScroll.PIXELS_PER_TICK = 4
-- wScrollPixelCounter runs the room's 160 or 128 pixels.
StoryScroll.DIRECTIONS = {
    scroll_left = { x = -1, z = 0, facing = "west", ticks = 40 },
    scroll_right = { x = 1, z = 0, facing = "east", ticks = 40 },
    scroll_down = { x = 0, z = 1, facing = "south", ticks = 32 },
    scroll_up = { x = 0, z = -1, facing = "north", ticks = 32 },
}
StoryScroll.EDGE = { west = 152, east = 8, north = 128, south = 16 }

local function failure(message)
    return { ok = false, error = message }
end

function StoryScroll.new(app, rebind)
    return setmetatable({ app = app, rebind = rebind, active = nil }, StoryScroll)
end

-- $EF 00:0E7F, wNextRoomOverride: the next scroll's target, consumed by it (01:4562) whether a script
-- scrolls or the player walks out (love/app/room_flow.lua).
function StoryScroll:set_next_room(x, z)
    self.app.next_room = { x = x, z = z }
    return { ok = true }
end

function StoryScroll:start(operation)
    local direction = StoryScroll.DIRECTIONS[operation]
    if self.active then return failure("a room scroll is already running") end
    local location = self.app.room_session.location
    local room = self.app.next_room or { x = location.room.x + direction.x, z = location.room.z + direction.z }
    if room.x < 0 or room.z < 0 then return failure(operation .. " leaves the map") end
    self.app.simulation:face(direction.facing)
    self.active = { direction = direction, room = room, map = location.map, elapsed = 0 }
    self.app.next_room = nil
    return { ok = true, complete = false }
end

-- The authored world scrolls the camera, so the slide is a held picture and then the new room.
function StoryScroll:tick()
    local active, app = self.active, self.app
    if not active then return failure("no room scroll is running") end
    active.elapsed = active.elapsed + 1
    if active.elapsed < active.direction.ticks then return { ok = true, complete = false } end
    self.active = nil
    local source = app.world:source_pixel_position(app.simulation.position) or { x = 80, y = 64 }
    local edge = StoryScroll.EDGE[active.direction.facing]
    if active.direction.x ~= 0 then source.x = edge else source.y = edge end
    -- Someone a script put outside the picture stays outside it.
    if app.simulation.out_of_view then source.x = 168 end
    local entered = RoomLoad.enter(app, { map = active.map, room = active.room }, source)
    if not entered.ok then return entered end
    local bound = self.rebind(entered.current)
    if not bound.ok then return bound end
    return { ok = true, complete = true, location = entered.location }
end

return StoryScroll
