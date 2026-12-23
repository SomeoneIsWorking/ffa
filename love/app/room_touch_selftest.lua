-- The player walks from the New Game spawn onto 00(8,7)'s door, rides its touch trigger into Topple
-- 0E(0,1), and walks onto Topple's exit trigger back to map $00, through App:update with held keys
-- (issue 0170). Each door script loads and then runs the target room's entry script with $EC (0169).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local RoomLoad = require("love.app.room_load_selftest")
local Reach = require("love.game.navigation_reach")
local RoomScripts = require("love.assets.room_scripts")
local RoomTouch = require("love.app.room_touch")
local ScriptPointers = require("love.assets.script_pointers")

local Selftest = {}

local KEYS = { right = "right", left = "left", up = "up", down = "down" }
-- One tile below 00(8,7)'s door metatile (4,1): walking up from here crosses onto it.
local BELOW_DOOR = { room_x = 8, room_z = 7, x = 72, y = 40 }
local DOOR_SCRIPT, EXIT_SCRIPT = 0x0271, 0x0291
local ENTER, LEAVE = 0x04, 0x88

local function walk(app, direction, ticks)
    app.input:keypressed(KEYS[direction])
    for _ = 1, ticks do
        app:update(App.FIXED_STEP_SECONDS)
        if app.room_story_session and app.room_story_session:is_active() then break end
    end
    app.input:keyreleased(KEYS[direction])
end

-- The way to Topple crosses room (9,8), where someone cries for help as the player enters and the music changes as they leave.
local QUEST_STORIES = 2

-- One half-cell step of a longer walk, read through whatever story it starts; how many stories that was.
local function step_through(app, direction)
    local stories, walked = 0, 0
    app.input:keypressed(KEYS[direction])
    while walked < Reach.LATTICE_TICKS do
        app:update(App.FIXED_STEP_SECONDS)
        walked = walked + 1
        if app.room_story_session and app.room_story_session:is_active() then
            app.input:keyreleased(KEYS[direction])
            Activation.finish_story(app)
            app.input:keypressed(KEYS[direction])
            stories = stories + 1
        end
    end
    app.input:keyreleased(KEYS[direction])
    return stories
end

-- Nodes whose probes reach the door metatile: x 64..80 straddle or cover column 4, y 24..32 put the
-- lower 8px row in metatile row 1. The walk keeps off them so only the last step crosses the edge.
local function on_door(app, position)
    local room = app.world:room_position(position)
    local source = app.world:source_pixel_position(position)
    return room.x == BELOW_DOOR.room_x and room.z == BELOW_DOOR.room_z and source.x >= 64 and source.x <= 80
        and source.y >= 24 and source.y <= 32
end

-- Breadth-first over the half-cell moves the shipping movement owner makes, to `goal` (room and
-- source pixels) without passing a node `avoid` names; the directions of the path, or nil.
function Selftest.path_to(app, goal, avoid)
    local edges = {}
    Reach.search(app.world, app.prop_collision, app.simulation.position, nil, function(from, reached)
        local key = Reach.key(from)
        edges[key] = edges[key] or {}
        edges[key][#edges[key] + 1] = reached
    end)
    local start = Reach.key(app.simulation.position)
    local seen, queue, head = { [start] = { position = app.simulation.position } }, { start }, 1
    while head <= #queue do
        local key = queue[head]
        head = head + 1
        local node = seen[key]
        local source = app.world:source_pixel_position(node.position)
        local room = app.world:room_position(node.position)
        if room.x == goal.room_x and room.z == goal.room_z and source.x == goal.x and source.y == goal.y then
            local directions = {}
            while seen[key].from do
                table.insert(directions, 1, seen[key].direction)
                key = seen[key].from
            end
            return directions
        end
        for _, reached in ipairs(edges[key] or {}) do
            local reached_key = Reach.key(reached)
            if not seen[reached_key] and not avoid(app, reached) then
                local direction = reached.x > node.position.x and "right" or reached.x < node.position.x and "left"
                    or reached.z > node.position.z and "down" or "up"
                seen[reached_key] = { position = reached, from = key, direction = direction }
                queue[#queue + 1] = reached_key
            end
        end
    end
    return nil
end

-- The story the touch started, its trigger, and its script source.
local function started_touch(app, rom, script_index, direction)
    local session = app.room_story_session
    assert(session and session:is_active(), string.format("the touch must start script $%04x", script_index))
    local runner = session.runner
    local source = assert(ScriptPointers.source_for_index(rom, script_index))
    assert(runner.frames[1].source_key == source.rom_offset, string.format(
        "the touch started $%x, not script $%04x", runner.frames[1].source_key, script_index))
    assert(runner.trigger.collision_flags == 0xC9 and runner.trigger.player_facing == direction,
        string.format("script $%04x must run with C = $c9 and A = $%02x", script_index, direction))
end

-- New Game, the walk to 00(8,7)'s door and its touch into Topple 0E(0,1), through App:update.
function Selftest.walk_into_topple(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    local directions = assert(Selftest.path_to(app, BELOW_DOOR, on_door), "no authored path from the spawn reaches the tile below 00(8,7)'s door")
    local stories = 0
    for _, direction in ipairs(directions) do stories = stories + step_through(app, direction) end
    assert(stories == QUEST_STORIES, string.format("the walk to the door ran %d stories, not room (9,8)'s %d", stories, QUEST_STORIES))
    local below = app.world:source_pixel_position(app.simulation.position)
    assert(below.x == BELOW_DOOR.x and below.y == BELOW_DOOR.y, "the walk did not reach the tile below the door")

    walk(app, "up", Reach.LATTICE_TICKS)
    started_touch(app, rom, DOOR_SCRIPT, ENTER)
    local inbound = RoomLoad.run_story(app)
    RoomLoad.assert_topple_entered(app)
    return app, #directions, inbound
end

-- A door whose far side is not built keeps the player outside: with Topple's rooms taken out of the
-- authored set, 00(8,7)'s door starts no story, holds the player at the threshold and lets them leave.
local function closed_door(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local below = assert(app.world:position_from_source({ x = BELOW_DOOR.room_x, z = BELOW_DOOR.room_z },
        { x = BELOW_DOOR.x, y = BELOW_DOOR.y }))
    assert(app.simulation:place(below))
    app:update(App.FIXED_STEP_SECONDS)
    local authors = app.room_session.authors
    app.room_session.authors = function(session, location)
        return location.map ~= 0x0E and authors(session, location)
    end
    local function started()
        return app.room_story_session and app.room_story_session:is_active()
    end
    walk(app, "up", 3 * Reach.LATTICE_TICKS)
    assert(not started() and app.room_session.location.map == 0x00, "a door to an unbuilt place must stay closed")
    assert(app.simulation.position.z > below.z - 1, "a closed door must hold the player at its threshold")
    walk(app, "down", 2 * Reach.LATTICE_TICKS)
    assert(not started() and app.simulation.position.z > below.z, "the player must walk away from a closed door")
end

-- Every door, stair and bed of the game leads somewhere built.
local function assert_all_open(app)
    local count = 0
    for map = 0, 15 do
        for room = 0, 0xFF do
            local at = { x = math.floor(room / 16), z = room % 16 }
            if app.room_session:authors({ map = map, room = at }) then
                local record = RoomScripts.record(app.room_session.scripts_by_map[map], at)
                for _, touch in ipairs(record and record.touch_scripts or {}) do
                    count = count + 1
                    assert(touch.unused or RoomTouch.is_open(app, touch.story),
                        string.format("map $%02X room (%d,%d) touch $%02X is shut", map, at.x, at.z, touch.position))
                end
            end
        end
    end
    assert(count > 500, "the game's touch scripts are not all there")
end

function Selftest.run(filesystem, rom)
    closed_door(filesystem, rom)
    local app, steps, inbound = Selftest.walk_into_topple(filesystem, rom)
    assert_all_open(app)

    -- Topple's exit metatile (7,7) lies one tile below the arrival at (120,112).
    assert(app.progression:set_script_flag(RoomLoad.STORY_FLAG_0C0, true).ok)
    walk(app, "down", Reach.LATTICE_TICKS)
    started_touch(app, rom, EXIT_SCRIPT, 0x08)
    local outbound, entered = RoomLoad.run_story(app)
    RoomLoad.assert_returned(app, entered)

    -- The return stands the player on the door metatile: no edge, no probe, no script.
    local standing = app.room_story_session
    for _ = 1, 120 do app:update(App.FIXED_STEP_SECONDS) end
    assert(app.room_story_session == standing and not standing:is_active(),
        "standing on the trigger tile must not run its script again")
    -- Stepping off runs the door script with bit 7 set, which its sIF_TRIGGERED_ON_BY skips.
    walk(app, "down", Reach.LATTICE_TICKS)
    started_touch(app, rom, DOOR_SCRIPT, LEAVE)
    RoomLoad.run_story(app)
    assert(app.room_session.location.map == 0x00, "leaving the door tile must not load Topple")
    -- Stepping back on is a new edge, and the door opens again.
    walk(app, "up", Reach.LATTICE_TICKS)
    started_touch(app, rom, DOOR_SCRIPT, ENTER)
    print(string.format("touch walk-in: %d half-cell steps from the spawn to 00(8,7)'s door; its touch runs "
        .. "script_0271 into 0E(0,1) in %d frames and Topple's exit touch returns in %d; standing on the "
        .. "door is silent, stepping off runs it with bit 7 and stepping back on opens it again",
        steps, inbound, outbound))
    return true
end

return Selftest
