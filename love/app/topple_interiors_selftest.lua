-- From Topple's arrival the player walks through a house door into its shared interior and back out
-- through the interior's door, through App:update with held keys (issues 0170, 0171). The touch script
-- sets the location ($C5) and loads the interior; a move request into the interior's south door runs
-- the door byte's location-return script, which loads back to the Topple room it was entered from.
local App = require("love.app")
local RoomLoad = require("love.app.room_load")
local RoomLoadTest = require("love.app.room_load_selftest")
local RoomTouch = require("love.app.room_touch_selftest")
local Activation = require("love.app.room_story_activation_selftest")
local Reach = require("love.game.navigation_reach")
local ScriptPointers = require("love.assets.script_pointers")

local Selftest = {}

local KEYS = { right = "right", left = "left", up = "up", down = "down" }
local NORTH, SOUTH = 0x04, 0x08

-- Holds a direction one tick at a time until the position moves `pixels` source pixels or a story starts.
local function hold(app, direction, ticks)
    app.input:keypressed(KEYS[direction])
    for _ = 1, ticks do
        app:update(App.FIXED_STEP_SECONDS)
        if app.room_story_session and app.room_story_session:is_active() then break end
    end
    app.input:keyreleased(KEYS[direction])
    return app.room_story_session and app.room_story_session:is_active()
end

local function assert_started(app, rom, script_index, trigger, flags)
    local session = app.room_story_session
    assert(session and session:is_active(), string.format("script $%04x must start", script_index))
    local source = assert(ScriptPointers.source_for_index(rom, script_index))
    assert(session.runner.frames[1].source_key == source.rom_offset,
        string.format("started $%x, not script $%04x", session.runner.frames[1].source_key, script_index))
    assert(session.runner.trigger.player_facing == trigger and session.runner.trigger.collision_flags == flags,
        string.format("script $%04x must run with A = $%02x and C = $%02x", script_index, trigger, flags))
end

-- Walks `direction` until a touch starts `script_index`, runs it, and checks the interior it loads.
local function enter(app, rom, direction, script_index, map, room, location)
    assert(hold(app, direction, 128), string.format("walking %s must reach the door of script $%04x",
        direction, script_index))
    assert_started(app, rom, script_index, direction == "up" and NORTH or SOUTH, 0xC9)
    RoomLoadTest.run_story(app)
    local arrival = RoomLoad.player_source(9, 12)
    RoomLoadTest.assert_on_map(app, map, room.x, room.z, arrival.x, arrival.y)
    assert(app.progression.script_flags[0x0E + 1] % 0x40 == location,
        string.format("$C5 must set location %d", location))
    assert(app.room_session.doors, "a templated interior installs its door states")
end

-- One down-press at the arrival runs the interior's south door byte, before the player moves.
local function leave(app, rom, door_byte, room_x, room_z, source_x, source_y)
    local before = app.simulation.position
    assert(hold(app, "down", 1), "the first move request into the south door must run its script")
    assert(app.simulation.position == before and app.simulation.facing == "south",
        "the door refuses the move and turns the player")
    assert_started(app, rom, door_byte, SOUTH, 0xC9)
    RoomLoadTest.run_story(app)
    RoomLoadTest.assert_on_map(app, 0x0E, room_x, room_z, source_x, source_y)
    assert(app.room_session.doors == nil, "an RLE map has no door states")
end

-- Nodes whose up/down probes reach any touch metatile of the room they stand in: x spans the
-- metatile's 16 pixels, y puts the lower 8px row inside it (room_touch_selftest's door rule).
local function on_trigger(app, position)
    local room = app.world:room_position(position)
    local source = app.world:source_pixel_position(position)
    local record = app.room_session:record(room)
    for _, touch in ipairs(record and record.touch_scripts or {}) do
        if source.x >= touch.x * 16 and source.x <= touch.x * 16 + 16
            and source.y >= touch.y * 16 + 8 and source.y <= touch.y * 16 + 16 then
            return true
        end
    end
    return false
end

-- Walks the authored path to `goal`, finishing any room entry story crossing a room edge starts.
local function walk_to(app, goal)
    local directions = assert(RoomTouch.path_to(app, goal, on_trigger), string.format(
        "no authored path reaches 0E(%d,%d) (%d,%d)", goal.room_x, goal.room_z, goal.x, goal.y))
    for _, direction in ipairs(directions) do
        if hold(app, direction, Reach.LATTICE_TICKS) then Activation.finish_story(app) end
    end
    local source = app.world:source_pixel_position(app.simulation.position)
    assert(source.x == goal.x and source.y == goal.y, "the walk did not reach its goal")
end

-- Each Topple house: the tile below its door, its touch script, the interior and location it loads,
-- the interior's south door byte and where that byte's return lands (00(8,7) arrival first).
local HOUSES = {
    { room_x = 0, room_z = 1, x = 120, y = 112, script = 0x02A8, map = 0x04, room = { x = 0, z = 1 },
        location = 12, door = 0x0004, back = { 0, 1, 120, 56 } },
    { room_x = 0, room_z = 1, x = 56, y = 88, script = 0x02A9, map = 0x03, room = { x = 0, z = 0 },
        location = 12, door = 0x000C, back = { 0, 1, 56, 88 } },
    { room_x = 0, room_z = 0, x = 40, y = 72, script = 0x02AA, map = 0x03, room = { x = 0, z = 1 },
        location = 10, door = 0x0008, back = { 0, 0, 40, 80 } },
    { room_x = 1, room_z = 0, x = 56, y = 72, script = 0x02A6, map = 0x02, room = { x = 0, z = 0 },
        location = 0, door = 0x0008, back = { 1, 0, 56, 72 } },
    { room_x = 1, room_z = 0, x = 104, y = 88, script = 0x02A7, map = 0x02, room = { x = 0, z = 1 },
        location = 0, door = 0x0004, back = { 1, 0, 104, 88 } },
}

function Selftest.run(filesystem, rom)
    local app = RoomTouch.walk_into_topple(filesystem, rom)
    for _, house in ipairs(HOUSES) do
        walk_to(app, house)
        enter(app, rom, "up", house.script, house.map, house.room, house.location)
        leave(app, rom, house.door, house.back[1], house.back[2], house.back[3], house.back[4])
    end
    print(string.format("Topple interiors: %d house doors walked through App:update; each touch sets its "
        .. "location and loads its shared interior (04(0,1), 03(0,0), 03(0,1), 02(0,0), 02(0,1)), and a "
        .. "down-press at the arrival runs the interior's door byte back to the house door (the inn's "
        .. "return to 0E(0,1) (120,56) matches the SameBoy oracle)", #HOUSES))
    return true
end

return Selftest
