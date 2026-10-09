-- Script room loads ($F3/$F4) through the shipping App (issue 0156): (3,8)'s poison-gas story loads
-- map $0F, which has no authored world, and then map $00 room (2,8), where play resumes. Topple's
-- door scripts load the authored map $0E and back (issue 0168), each followed by $EC (issue 0169).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Offstage = require("love.render.offstage")
local Program = require("love.assets.room_story_program")
local RoomLoad = require("love.app.room_load")
local Scripts = require("love.assets.room_scripts")
local ScriptPointers = require("love.assets.script_pointers")
local Snapshot = require("love.game.session_snapshot")
local Walkability = require("love.world.walkability")
local RoomFlow = require("love.app.room_flow")

local Selftest = {}

-- PLAYER_POISON is status bit 0, the mask script_03d6's sPLAYER_GIVE_STATUS 1 hands over.
local PLAYER_POISON = 0x01

local function tick(app, frame)
    if frame % 30 == 0 then app.input:keypressed("z") elseif frame % 30 == 5 then app.input:keyreleased("z") end
    app:update(App.FIXED_STEP_SECONDS)
end

local function in_room(app, x, z)
    local room = app.world:room_position(app.simulation.position)
    return room.x == x and room.z == z
end

local function poison_gas(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    app.simulation.position = assert(Activation.floor_in(app.world, 3, 8))
    local activated = RoomFlow.activate(app, true)
    assert(activated.ok, activated.error)
    assert(app.room_story_session and app.room_story_session:is_active(), "(3,8) must start script_03d6")
    local seen, frames = nil, 0
    for frame = 1, 4000 do
        local offstage = app.room_session:offstage()
        if offstage and not seen then
            local head = app.room_session.history:snapshot()
            seen = { map = offstage.map, x = offstage.room.x, z = offstage.room.z, head_map = head[1],
                head_room = head[2], label = Offstage.label(offstage), save = Snapshot.capture(app),
                position = { x = app.simulation.position.x, z = app.simulation.position.z } }
        end
        if not app.room_story_session:is_active() then break end
        tick(app, frame)
        frames = frame
    end
    assert(not app.room_story_session:is_active(), "the poison-gas story must run to its end: "
        .. tostring(app.room_story_session.runner.error))
    assert(seen and seen.map == 0x0F and seen.x == 5 and seen.z == 5 and seen.head_map == 0x0F
        and seen.head_room == 0x55, "$F3 to map $0F room (5,5) must go offstage and enter the cleared history")
    assert(seen.label == "Offstage: map $0F room (5,5) has no authored world")
    assert(not seen.save.ok and seen.save.error == "cannot save offstage")
    -- Back on map $00: room (2,8) at showPlayerAtTile's (11*8+8, 6*8+16), the room's own quest area.
    assert(app.room_session:offstage() == nil and app.room_session.location.map == 0x00)
    local active = app.room_session.active_room
    assert(active.x == 2 and active.z == 8 and in_room(app, 2, 8), "$F3 to 00(2,8) must move the player there")
    local source = app.world:source_pixel_position(app.simulation.position)
    assert(source.x == 96 and source.y == 64, string.format("player at source (%d,%d), not (96,64)",
        source.x, source.y))
    local head = app.room_session.history:snapshot()
    assert(head[1] == 0x00 and head[2] == 0x28 and head[3] == 0x0F and head[4] == 0x55)
    local record = app.room_session:record({ x = 2, z = 8 })
    assert(app.room_session.current.all_enemies_defeated_story == record.all_enemies_defeated_story
        and app.room_session.current.entry_story == nil and #app.actors == 0,
        "the load installs (2,8)'s area without running its entry script ($EC does that)")
    assert(app.player_status:has(PLAYER_POISON), "the story ends by poisoning the player")
    assert(app.room_story_visual_effects.fade_alpha == 0, "$BC must restore the normal palette")
    -- Play resumes on map $00 and the loaded area is left like any other.
    for frame = 1, 10 do tick(app, frame + 1) end
    assert(Snapshot.capture(app).ok, "a save is possible again on map $00")
    app.simulation.position = assert(Activation.floor_in(app.world, 2, 7))
    for frame = 1, 120 do
        if app.room_session.active_room.z == 7 then break end
        tick(app, frame)
    end
    assert(app.room_session.active_room.x == 2 and app.room_session.active_room.z == 7,
        "walking out of the loaded area activates its neighbour")
    return frames
end

-- A load to a map with no world, made through the same final setup the runner reaches, blocks play,
-- and a later load to map $00 restores it. The return targets the spawn's own 8px tile.
local function press_right(app)
    app.input:keypressed("right")
    for _ = 1, 30 do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased("right")
    app:update(App.FIXED_STEP_SECONDS)
end

local function offstage_round_trip(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local room = app.world:room_position(app.simulation.position)
    local spawn = app.world:source_pixel_position(app.simulation.position)
    local tile_x, tile_y = math.floor((spawn.x - 8) / 8), math.floor((spawn.y - 16) / 8)
    local before = { x = app.simulation.position.x, z = app.simulation.position.z, facing = app.simulation.facing }
    assert(before.facing ~= "east")
    local away = RoomLoad.place(app, { map = 0x0E, room_x = 1, room_y = 7, tile_x = 11, tile_y = 12 })
    assert(away.ok and away.offstage and app.room_session.active_room == nil)
    local offstage_script = app.room_session:run_room_script(app.simulation.position)
    assert(not offstage_script.ok and offstage_script.error
        == "$EC RunRoomScript at map $0E room (1,7) has no authored room record")
    press_right(app)
    assert(app.simulation.position.x == before.x and app.simulation.position.z == before.z
        and app.simulation.facing == before.facing, "offstage no gameplay tick runs")
    local back = RoomLoad.place(app, { map = 0x00, room_x = room.x, room_y = room.z, tile_x = tile_x, tile_y = tile_y })
    assert(back.ok and not back.offstage and app.room_session:offstage() == nil)
    local placed = app.world:source_pixel_position(app.simulation.position)
    local expected = RoomLoad.player_source(tile_x, tile_y)
    assert(in_room(app, room.x, room.z) and placed.x == expected.x and placed.y == expected.y)
    press_right(app)
    assert(app.simulation.facing == "east", "gameplay ticks again after the return to map $00")
end

-- Runs the active story to its end, acknowledging only its messages (a press with no message is an
-- attack), and answers the frames it took and every script source its call frames entered.
function Selftest.run_story(app)
    local entered = {}
    for frame = 1, 4000 do
        local runner = app.room_story_session.runner
        for _, call in ipairs(runner.frames) do entered[call.source_key] = true end
        if not app.room_story_session:is_active() then
            app.input:keyreleased("z")
            assert(runner.error == "", runner.error)
            return frame, entered
        end
        if app.message_controller:is_active() and frame % 30 == 0 then
            app.input:keypressed("z")
        elseif frame % 30 == 5 then
            app.input:keyreleased("z")
        end
        app:update(App.FIXED_STEP_SECONDS)
    end
    error("the story did not finish: " .. tostring(app.room_story_session.runner.error))
end

-- Runs one guest script as the story its touch trigger would start, to its end.
local function run_door_script(app, rom, script_index)
    local source = assert(ScriptPointers.source_for_index(rom, script_index))
    local decoded = Program.decode_set(rom, { source })
    assert(decoded.ok, decoded.error)
    local started = RoomFlow.start_story(app, app.room_session.current, { source = source, programs = decoded.programs })
    assert(started.ok, started.error)
    return Selftest.run_story(app)
end

function Selftest.assert_on_map(app, map, room_x, room_z, source_x, source_y)
    local entry = app.world_maps:entry(map)
    assert(app.world_map == map and app.world == entry.world and app.prop_collision == entry.prop_collision
        and app.room_art_runtime:current().map == map and app.map_collision.map == map,
        string.format("map $%02x must be installed in every app-level owner", map))
    local active = app.room_session.active_room
    assert(app.room_session.location.map == map and active.x == room_x and active.z == room_z
        and in_room(app, room_x, room_z), string.format("the player must be in $%02x(%d,%d)", map, room_x, room_z))
    local source = app.world:source_pixel_position(app.simulation.position)
    assert(source.x == source_x and source.y == source_y, string.format("player at source (%d,%d), not (%d,%d)",
        source.x, source.y, source_x, source_y))
    assert(Walkability.ground_at(app.world, app.prop_collision, app.simulation.position) ~= nil,
        "the player must stand on authored ground")
end

-- $EC after each load: 0E(0,1)'s script_00fb spawns one NPC from table 43; 00(8,7)'s script_0485, with
-- wScriptFlags0C.0 set, hands its story to the door script, whose sCALL script_0475 spawns from table 80.
-- The load already entered the cleared history, so $EC leaves it alone.
Selftest.TOPPLE_SPAWN_TABLE, Selftest.RETURN_SPAWN_TABLE = 43, 80
Selftest.RETURN_STORY_ENTRY, Selftest.RETURN_STORY_CALL = 0x39B4F, 0x39B01
Selftest.STORY_FLAG_0C0 = 0x60

function Selftest.assert_topple_entered(app)
    Selftest.assert_on_map(app, 0x0E, 0, 1, RoomLoad.player_source(14, 12).x, RoomLoad.player_source(14, 12).y)
    local head = app.room_session.history:snapshot()
    assert(head[1] == 0x0E and head[2] == 0x01 and head[3] == 0x00 and head[4] == 0x87,
        "$EC must not enter the cleared history a second time")
    assert(#app.actors == 1 and app.room_session.current.spawns.active_table == Selftest.TOPPLE_SPAWN_TABLE,
        "$EC must run 0E(0,1)'s setup prefix: one NPC from table 43")
end

function Selftest.assert_returned(app, entered)
    Selftest.assert_on_map(app, 0x00, 8, 7, RoomLoad.player_source(8, 2).x, RoomLoad.player_source(8, 2).y)
    local head = app.room_session.history:snapshot()
    assert(head[1] == 0x00 and head[2] == 0x87 and head[3] == 0x0E and head[4] == 0x01,
        "the cleared history keys both maps' rooms")
    assert(entered[Selftest.RETURN_STORY_ENTRY] and entered[Selftest.RETURN_STORY_CALL],
        "$EC must run 00(8,7)'s story from its hand-off pc as a call of the door script")
    assert(#app.actors == 1 and app.room_session.current.spawns.active_table == Selftest.RETURN_SPAWN_TABLE,
        "script_0475 must spawn its NPC from table 80")
end

-- 00(8,7)'s door touch runs script_0271: $F4 to 0E(0,1) tile (14,12), then $EC. 0E(0,1)'s exit touch
-- runs script_0291: $F4 to 00(8,7) tile (8,2), then $EC.
local function topple_round_trip(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    app.simulation.position = assert(Activation.floor_in(app.world, 8, 7))
    assert(RoomFlow.activate(app, true).ok)
    Activation.finish_story(app)
    local inbound = run_door_script(app, rom, 0x0271)
    Selftest.assert_topple_entered(app)
    local again = app.room_session:run_room_script(app.simulation.position)
    assert(not again.ok and again.error == "$EC RunRoomScript into an area with live NPCs is not ported")
    local saved = Snapshot.capture(app)
    assert(saved.ok and saved.snapshot.map == 0x0E, "a save on map $0E records its map: " .. tostring(saved.error))
    assert(app.progression:set_script_flag(Selftest.STORY_FLAG_0C0, true).ok)
    local outbound, entered = run_door_script(app, rom, 0x0291)
    Selftest.assert_returned(app, entered)
    return inbound, outbound
end

-- Every map-$00 story program set (entry, exit and all-enemies-defeated) now decodes through its
-- room loads: no program stops at $F3 or $F4.
local function corpus(rom)
    local scripts = assert(Scripts.decode(rom, 0x00))
    local seen, loads, stops, stopped_at_load = {}, 0, 0, 0
    local function count(programs)
        for key, program in pairs(programs or {}) do
            if not seen[key] then
                seen[key] = true
                for _, instruction in ipairs(program.instructions) do
                    if instruction.op == "load_room" or instruction.op == "load_room_instant" then loads = loads + 1 end
                end
                if program.unsupported then
                    stops = stops + 1
                    local opcode = program.unsupported.opcode
                    if opcode == 0xF3 or opcode == 0xF4 then stopped_at_load = stopped_at_load + 1 end
                end
            end
        end
    end
    for _, record in ipairs(scripts.rooms) do
        count(record.story_programs)
        count(record.exit_story.programs)
        count(record.all_enemies_defeated_story.programs)
    end
    assert(Program.handler_for(0xF3) == 0x11CE and Program.handler_for(0xF4) == 0x11B7)
    assert(stopped_at_load == 0 and loads > 0, string.format(
        "map-$00 stories: %d programs still stop at $F3/$F4", stopped_at_load))
    return loads, stops
end

function Selftest.run(filesystem, rom)
    local loads, stops = corpus(rom)
    local frames = poison_gas(filesystem, rom)
    offstage_round_trip(filesystem, rom)
    local inbound, outbound = topple_round_trip(filesystem, rom)
    print(string.format("room loads: map-$00 stories run past %d room loads and none stops at $F3/$F4 "
        .. "(%d programs stop at other opcodes); (3,8)'s poison gas goes offstage at 0F(5,5), returns to "
        .. "00(2,8) at source (96,64) and poisons in %d frames; an offstage round trip blocks and restores play; "
        .. "script_0271 loads 0E(0,1) and its $EC spawns table 43 in %d frames; script_0291 returns to 00(8,7) and "
        .. "its $EC runs script_0485's story as a call in %d", loads, stops, frames, inbound, outbound))
    return true
end

return Selftest
