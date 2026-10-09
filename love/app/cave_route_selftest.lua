-- The Mattock cave 0D through the App (issues 0172, 0175): from the New Game spawn the player walks
-- onto 00(9,6)'s cave mouth, whose touch (script_039c) loads 0D(0,7), and north through 0D(0,6) to
-- 0D(0,5)'s south doorway, where the rocks stop the walk. script_039b loads 0D(0,5); the Mattock
-- (item $3E, attackFrames[$46]) clears a rock through attackTile 01:526D, the player walks south
-- through the whole cave onto 0D(0,7)'s exit touch (script_039e) back to 00(9,6), and a reload
-- draws the rock again.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local MapHeader = require("love.assets.map_header")
local Program = require("love.assets.room_story_program")
local Reach = require("love.game.navigation_reach")
local RoomLoadTest = require("love.app.room_load_selftest")
local RoomTouch = require("love.app.room_touch_selftest")
local ScriptPointers = require("love.assets.script_pointers")
local RoomFlow = require("love.app.room_flow")

local Selftest = {}

local CAVE = 0x0D
local MATTOCK = 0x3E
local ROCK = { x = 4, z = 6, metatile = 0x2C }
local KEYS = { right = "right", left = "left", up = "up", down = "down" }

local function source(app)
    return app.world:source_pixel_position(app.simulation.position)
end

local function story_active(app)
    return app.room_story_session ~= nil and app.room_story_session:is_active()
end

local function walk(app, direction)
    app.input:keypressed(KEYS[direction])
    for _ = 1, Reach.LATTICE_TICKS do
        app:update(App.FIXED_STEP_SECONDS)
        if story_active(app) then break end
    end
    app.input:keyreleased(KEYS[direction])
end

-- Nodes whose probes reach touch metatile (x, y) of the room: the walk keeps off them.
local function on_touch(room_x, room_z, x, y)
    return function(app, position)
        local room, at = app.world:room_position(position), app.world:source_pixel_position(position)
        return room.x == room_x and room.z == room_z and at.x >= x * 16 and at.x <= x * 16 + 16
            and at.y >= y * 16 + 8 and at.y <= y * 16 + 16
    end
end

local function walk_to(app, goal, avoid)
    local directions = assert(RoomTouch.path_to(app, goal, avoid), string.format(
        "no authored path reaches room (%d,%d) source (%d,%d)", goal.room_x, goal.room_z, goal.x, goal.y))
    for _, direction in ipairs(directions) do
        walk(app, direction)
        if story_active(app) then Activation.finish_story(app) end
    end
    local at = source(app)
    assert(at.x == goal.x and at.y == goal.y, "the walk did not reach its goal")
    return #directions
end

local function assert_at(app, map, room_x, room_z, x, y, what)
    local location, at = app.room_session.location, source(app)
    assert(location.map == map and location.room.x == room_x and location.room.z == room_z
        and at.x == x and at.y == y, string.format("%s must stand at $%02X(%d,%d) (%d,%d), not $%02X(%d,%d) (%d,%d)",
        what, map, room_x, room_z, x, y, location.map, location.room.x, location.room.z, at.x, at.y))
end

-- Steps toward the touch start `script_index`, which runs to its end.
local function touch(app, rom, script_index, direction, steps)
    for _ = 1, steps do
        if not story_active(app) then walk(app, direction) end
    end
    assert(story_active(app), string.format("the touch must start script $%04x", script_index))
    local expected = assert(ScriptPointers.source_for_index(rom, script_index))
    assert(app.room_story_session.runner.frames[1].source_key == expected.rom_offset,
        string.format("the touch must run script $%04x", script_index))
    RoomLoadTest.run_story(app)
end

local function rock_tile(app)
    local art = app.room_art_runtime:current()
    return art.rooms[MapHeader.room_index(art, 0, 5)][ROCK.z * 10 + ROCK.x + 1]
end

local function load_cave_top(app, rom)
    local script = assert(ScriptPointers.source_for_index(rom, 0x039B))
    local decoded = Program.decode_set(rom, { script })
    assert(decoded.ok, decoded.error)
    local started = RoomFlow.start_story(app, app.room_session.current, { source = script, programs = decoded.programs },
        { player_facing = 0x04, collision_flags = 0xC9 })
    assert(started.ok, started.error)
    RoomLoadTest.run_story(app)
    assert_at(app, CAVE, 0, 5, 136, 32, "script_039b's load")
    assert(rock_tile(app) == ROCK.metatile and app.world.closed["4,46"], "0D(0,5)'s rock (4,6) is a closed gate")
end

-- New Game, the walk to 00(9,6)'s cave mouth and its touch into 0D(0,7), through App:update.
function Selftest.walk_into_cave(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local steps = walk_to(app, { room_x = 9, room_z = 6, x = 104, y = 40 }, on_touch(9, 6, 6, 1))
    touch(app, rom, 0x039C, "up", 1)
    assert_at(app, CAVE, 0, 7, 136, 112, "script_039c's load")
    return app, steps
end

function Selftest.run(filesystem, rom)
    local app, steps = Selftest.walk_into_cave(filesystem, rom)
    local exit_touch = on_touch(0, 7, 8, 6)
    -- The arrival (8.5, 7.0) is on the edge of AoM's south wall row; the first step is north.
    walk(app, "up")
    assert(source(app).y < 112, "the player steps north off script_039c's arrival")
    local doorway = walk_to(app, { room_x = 0, room_z = 5, x = 72, y = 120 }, exit_touch)
    assert(RoomTouch.path_to(app, { room_x = 0, room_z = 5, x = 72, y = 88 }, exit_touch) == nil,
        "0D(0,5)'s rocks close its south doorway to the cave below")

    load_cave_top(app, rom)
    local given = app.inventory:give_item(MATTOCK)
    assert(given.ok and given.added and app.inventory:equip_item(MATTOCK))
    walk_to(app, { room_x = 0, room_z = 5, x = 72, y = 88 }, function() return false end)
    walk(app, "down")
    -- FFA's probe at y 96 tests 8px row 12, the rock's metatile row 6, and stops the player there.
    assert(source(app).y == 96, "the rock at (4,6) stops the walk south at the edge of metatile row 6")
    local uses = app.inventory.item_amounts[given.slot]
    app.input:keypressed("c")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("c")
    assert(app.last_player_effect.ok and app.last_player_effect.no_effect and app.attack_runtime:is_active(),
        "the Mattock launches its attack frame")
    for _ = 1, 60 do app:update(App.FIXED_STEP_SECONDS) end
    assert(app.inventory.item_amounts[given.slot] == uses - 1, "a Mattock swing spends one use")
    assert(rock_tile(app) == 0 and not app.world.closed["4,46"], "the Mattock's last record writes metatile 0 at (4,6)")
    for _ = 1, 4 do walk(app, "down") end
    -- From the rock's edge (y 96) four half-cell steps reach the open seam into 0D(0,6) (issue 0175).
    assert(app.simulation.position.z >= 5 * 8 + 7, "the player walks through the cleared rock into the south doorway row")
    local crossing = walk_to(app, { room_x = 0, room_z = 7, x = 136, y = 88 }, exit_touch)
    touch(app, rom, 0x039E, "down", 2)
    assert_at(app, 0x00, 9, 6, 104, 32, "script_039e's return")

    load_cave_top(app, rom)
    print(string.format("cave route: %d half-cell steps to 00(9,6)'s mouth, script_039c into 0D(0,7), %d north "
        .. "through 0D(0,6) to 0D(0,5)'s rock-closed south doorway; in 0D(0,5) the Mattock (type $46) clears rock "
        .. "(4,6) through attackTile 01:526D, the player walks %d south through the cave onto script_039e back to "
        .. "00(9,6), and script_039b's reload draws the rock again", steps, doorway, crossing))
    return true
end

return Selftest
