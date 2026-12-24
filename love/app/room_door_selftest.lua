-- Door states through the App: script_0001's sOPEN_SOUTH opens the inn's south door (wDoorStates and the
-- open picture), the player walks into the doorway, and a save there loads with the door open again
-- (loadSRAMInitScriptOpenDoorIfInDoorway 02:7ABF); a save away from the doorway loads it closed, as the
-- guest's save holds no wDoorStates. Closing the door pushes the player in the doorway back to y = $70.
local App = require("love.app")
local Door = require("love.game.room_door")
local MapCollision = require("love.assets.map_collision")
local MapHeader = require("love.assets.map_header")
local Program = require("love.assets.room_story_program")
local RoomDoor = require("love.app.room_door")
local RoomLoad = require("love.app.room_load")
local RoomLoadTest = require("love.app.room_load_selftest")
local Activation = require("love.app.room_story_activation_selftest")
local ScriptPointers = require("love.assets.script_pointers")
local RoomFlow = require("love.app.room_flow")
local SaveResume = require("love.app.save_resume")
local SessionSnapshot = require("love.game.session_snapshot")
local SessionLifecycle = require("love.app.session_lifecycle")

local Selftest = {}

local INN = { map = 0x04, x = 0, z = 1 }
local PUSH_SCRIPT = 0x0001
local SOUTH_BIT = 3

local function south_open(app)
    return math.floor(app.room_session.doors.states / Door.SOUTH) % 2 == 1
end

-- The inn's two south door cells as the live art holds them.
local function south_cells(app)
    local art = app.room_art_runtime:current()
    local tiles = art.rooms[MapHeader.room_index(art, INN.x, INN.z)]
    local cells = MapCollision.door_cells(SOUTH_BIT)
    return tiles[cells[1] + 1], tiles[cells[2] + 1]
end

local function source(app)
    return app.world:source_pixel_position(app.simulation.position)
end

local function hold_down_to(app, y)
    app.input:keypressed("down")
    for _ = 1, 64 do
        if source(app).y >= y then break end
        app:update(App.FIXED_STEP_SECONDS)
        assert(not (app.room_story_session and app.room_story_session:is_active()),
            "the open south door must not run its door byte")
    end
    app.input:keyreleased("down")
    assert(source(app).y == y, string.format("the walk down must stop at source y %d, not %d", y, source(app).y))
end

-- With `away` the hero is on another map by the time the save is loaded, and every door is drawn shut again (issue 0238).
local function save_and_load(app, away)
    local captured = SessionSnapshot.capture(app, SaveResume.capture(app))
    assert(captured.ok, captured.error)
    if away then
        assert(RoomLoad.place(app, { map = 0x01, room_x = 4, room_y = 1, tile_x = 8, tile_y = 8 }).ok)
        Activation.finish_story(app)
        assert(RoomLoad.place(app, { map = 0x04, room_x = 0, room_y = 1, tile_x = 9, tile_y = 12 }).ok)
        Activation.finish_story(app)
    end
    local restored = SessionLifecycle.restore_save(app, captured.snapshot)
    assert(restored.ok, restored.error)
end

-- Pressed against, a closed castle door opens and lets the player through both rooms' halves of the doorway
-- (docs/issues/0194): out of Willy's cell 04(4,1), whose north door is the way out, and back in.
local function walk_through(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    assert(RoomLoad.place(app, { map = 0x04, room_x = 4, room_y = 1, tile_x = 9, tile_y = 6 }).ok)
    local function hold(key, room_z)
        app.input:keypressed(key)
        for _ = 1, 400 do
            if app.room_session.location.room.z == room_z then break end
            app:update(App.FIXED_STEP_SECONDS)
        end
        app.input:keyreleased(key)
        assert(app.room_session.location.room.z == room_z, "holding " .. key .. " leads through the door it opens")
    end
    hold("up", 0)
    hold("down", 1)
    save_and_load(app, true)
    local before = app.simulation.position.z
    app.input:keypressed("down")
    for _ = 1, 30 do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased("down")
    assert(app.simulation.position.z > before + 1, "a save on the threshold of a north door loads in a shut door")
end

-- Along the west wall of 08(2,5), half over it as our rooms allow, the hero passes its shut door (issue 0232).
local function walk_past(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    assert(RoomLoad.place(app, { map = 0x08, room_x = 2, room_y = 5, tile_x = 4, tile_y = 6 }).ok)
    Activation.finish_story(app)
    for _, target in ipairs(app.targets) do target.active = false end
    app.npc_runtime.actors = {}
    local at = { x = 21, z = 43 }
    at.y = assert(app.world:floor_at(at))
    assert(app.simulation:place(at))
    app.input:keypressed("down")
    for _ = 1, 120 do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased("down")
    assert(app.simulation.position.z > 45, "a shut side door holds the hero who walks along its wall")
end

-- Come up the stairs into 0B(4,6), the hero leaves by its open east door (issue 0235).
local function walk_out_after_stairs(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    assert(RoomLoad.place(app, { map = 0x01, room_x = 4, room_y = 1, tile_x = 8, tile_y = 8 }).ok)
    Activation.finish_story(app)
    assert(RoomLoad.place(app, { map = 0x0B, room_x = 4, room_y = 6, tile_x = 14, tile_y = 7 }).ok)
    Activation.finish_story(app)
    app.input:keypressed("right")
    for _ = 1, 120 do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased("right")
    assert(app.room_session.location.room.x == 5, "an open door is shut to the hero who came up the stairs beside it")
end

function Selftest.run(filesystem, rom)
    walk_through(filesystem, rom)
    walk_out_after_stairs(filesystem, rom)
    walk_past(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local placed = RoomLoad.place(app, { map = INN.map, room_x = INN.x, room_y = INN.z, tile_x = 9, tile_y = 12 })
    assert(placed.ok, placed.error)
    assert(not south_open(app), "a script load into the inn leaves its south door closed")
    local collision = app.map_collision
    local open_pair = MapCollision.door_picture(collision, SOUTH_BIT, 0)

    local script = assert(ScriptPointers.source_for_index(rom, PUSH_SCRIPT))
    local decoded = Program.decode_set(rom, { script })
    assert(decoded.ok, decoded.error)
    local started = RoomFlow.start_story(app, app.room_session.current, { source = script, programs = decoded.programs },
        { player_facing = Door.SOUTH, collision_flags = RoomDoor.TRIGGER_FLAGS })
    assert(started.ok, started.error)
    RoomLoadTest.run_story(app)
    local first, second = south_cells(app)
    assert(south_open(app) and first == open_pair[2] and second == open_pair[1],
        "script_0001 with A = south must open the south door and draw picture 0")

    -- Source y 120 is 8px tile D = 13, the doorway row the init script opens the south door from.
    hold_down_to(app, 120)
    save_and_load(app)
    assert(south_open(app), "a save in the south doorway loads with the south door open")
    first, second = south_cells(app)
    assert(first == open_pair[2] and second == open_pair[1], "the restored door draws its open picture")

    local closed = RoomDoor.execute(app, { op = "door", direction = Door.SOUTH, open = false })
    assert(closed.ok, closed.error)
    local closed_pair = MapCollision.door_picture(collision, SOUTH_BIT, app.room_session.doors.bytes[SOUTH_BIT + 1])
    first, second = south_cells(app)
    assert(not south_open(app) and source(app).y == 0x70 and first == closed_pair[2] and second == closed_pair[1],
        "closing the south door pushes the player in the doorway to y = $70 and draws its own picture")

    assert(RoomDoor.execute(app, { op = "door", direction = Door.SOUTH, open = true }).ok and south_open(app))
    save_and_load(app)
    assert(not south_open(app), "the guest's save holds no wDoorStates: away from a doorway it loads closed")
    print("room door states: script_0001 opens the inn's south door through $E2, the doorway save at D = 13 "
        .. "loads it open (02:7ABF), closeDoor pushes the player to y = $70, and a save at y = $70 loads it closed")
    return true
end

return Selftest
