-- Quest areas through the shipping App: leaving an area runs its exit script (N+1) before the next
-- area loads, and killing its last enemy marks it cleared and runs its all-enemies-defeated script (N+2).
local App = require("love.app")
local Scripts = require("love.assets.map00_room_scripts")
local Activation = require("love.app.room_story_activation_selftest")
local RoomSession = require("love.app.room_session")

local Selftest = {}

local function tick(app)
    app:update(App.FIXED_STEP_SECONDS)
end

local function in_room(app, room)
    local active = app.room_session.active_room
    return active.x == room.x and active.z == room.z
end

local function record(app, room)
    return app.room_session.scripts.rooms[room.z * 16 + room.x + 1]
end

local function root(story)
    return story.programs[story.source.rom_offset]
end

-- Acknowledges the area's entry story's messages until it finishes.
local function finish_story(app)
    for frame = 1, 4000 do
        if not app.room_story_session or not app.room_story_session:is_active() then
            app.input:keyreleased("z")
            return
        end
        if frame % 30 == 0 then app.input:keypressed("z") elseif frame % 30 == 5 then app.input:keyreleased("z") end
        tick(app)
    end
    error("room story did not finish")
end

local function enter(filesystem, rom, area)
    local app = Activation.new_session(filesystem, rom)
    app.simulation.position = assert(Activation.floor_in(app.world, area.x, area.z))
    local activated = app:activate_room(true)
    assert(activated.ok, activated.error)
    finish_story(app)
    return app
end

-- The exit story starts in the old area's context and the neighbour loads only once it completes.
local function cross(app, area, neighbour)
    local old_actors = app.actors
    app.simulation.position = assert(Activation.floor_in(app.world, neighbour.x, neighbour.z))
    tick(app)
    assert(in_room(app, area) and app.actors == old_actors and app.room_session:is_departing()
        and app.room_story_session:is_active(),
        string.format("leaving (%d,%d) must start its exit script before (%d,%d) loads",
            area.x, area.z, neighbour.x, neighbour.z))
    local exit_events = app.room_story_events
    for _ = 1, 60 do
        if in_room(app, neighbour) then break end
        tick(app)
    end
    assert(in_room(app, neighbour) and not app.room_session:is_departing() and app.actors ~= old_actors,
        "the neighbour activates once the exit script completes")
    for _ = 1, 4 do tick(app) end
    assert(in_room(app, neighbour) and not app.room_session:is_departing()
        and app.room_story_events ~= exit_events, "the exit script runs once per departure")
    return exit_events
end

local function assert_exit(filesystem, rom, area, neighbour, gate_set)
    local app = enter(filesystem, rom, area)
    local exit_story = record(app, area).exit_story
    local program = root(exit_story)
    assert(Scripts.runs_story(exit_story) and program.instructions[1].op == "if_flags"
        and program.instructions[2].op == "set_music")
    local gate = program.instructions[1].conditions[1]
    assert(gate >= 0x80, "the exit music is gated on a clear flag")
    assert(app.progression:set_script_flag(gate % 0x80, gate_set).ok)
    local events = cross(app, area, neighbour)
    local music = program.instructions[2].operand
    if gate_set then
        assert(#events.music_requests == 0, "a set gate flag skips the exit music")
    else
        assert(#events.music_requests == 1 and events.music_requests[1] == music,
            string.format("(%d,%d)'s exit script must request music %d", area.x, area.z, music))
    end
    return music
end

local function kill_all(app)
    for _, target in ipairs(app.targets) do
        target.pending_damage, target.damage_timer = 0x8000 + target.current_hp, 1
    end
end

local function assert_cleared_on_kill(filesystem, rom)
    local start = { x = 7, z = 5 }
    local app = Activation.new_session(filesystem, rom)
    assert(in_room(app, start) and #app.targets > 0)
    local living = app.room_session.census.living
    assert(living > 0 and living == #app.targets, "entry primes the census with the area's enemies")
    assert(not Scripts.runs_story(record(app, start).all_enemies_defeated_story))
    kill_all(app)
    tick(app)
    local history = app.room_session.history.bytes
    assert(app.room_session.census.living == 0 and history[1] == 0x80 and history[2] == 0x75,
        "the last kill marks the area cleared at the head of the history")
    assert(not app.progression:get_script_flag(RoomSession.RECENTLY_CLEARED_FLAG).set)
    local east = { x = 8, z = 5 }
    app.simulation.position = assert(Activation.floor_in(app.world, east.x, east.z))
    tick(app)
    assert(in_room(app, east) and not app.progression:get_script_flag(RoomSession.RECENTLY_CLEARED_FLAG).set)
    app.simulation.position = assert(Activation.floor_in(app.world, start.x, start.z))
    tick(app)
    assert(in_room(app, start) and app.progression:get_script_flag(RoomSession.RECENTLY_CLEARED_FLAG).set,
        "returning to a recently cleared area sets script flag 7 before its setup runs")
    return #app.targets
end

-- (9,8) has no authored terrain, so its real decoded $00F7 runs as the start area's script.
local function assert_defeated_story(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local story = app.room_session.scripts.rooms[8 * 16 + 9 + 1].all_enemies_defeated_story
    local program = root(story)
    local gate, music, flag = program.instructions[1].conditions[1], program.instructions[2].operand,
        program.instructions[3].operand
    assert(gate == 0x80 + flag and program.instructions[3].op == "set_flag")
    app.room_session.current.all_enemies_defeated_story = story
    kill_all(app)
    tick(app)
    assert(app.room_story_session and app.room_story_session:is_active(),
        "the drop to zero starts the area's all-enemies-defeated script")
    local events = app.room_story_events
    finish_story(app)
    assert(#events.music_requests == 1 and events.music_requests[1] == music
        and app.progression:get_script_flag(flag).set and app.room_session.history.bytes[1] >= 0x80)
    for _ = 1, 4 do tick(app) end
    assert(app.room_story_events == events and #events.music_requests == 1, "zero fires once")
end

-- runScriptByIndex 00:31AD: while a script runs the request is dropped, the area still marked cleared.
local function assert_dropped_while_running(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local session = app.room_session
    session.current.all_enemies_defeated_story = session.scripts.rooms[8 * 16 + 9 + 1].all_enemies_defeated_story
    for _, entry in ipairs(app.targets) do
        entry.active = false
        assert(app.room_npc_lifecycle:commit_death(entry.object_id, { ok = true, converted = false }).ok)
    end
    local dropped = session:check_all_enemies_defeated(true)
    assert(dropped.ok and dropped.all_defeated and dropped.dropped and dropped.story == nil
        and session.history.bytes[1] >= 0x80 and session.census.living == 0)
    local later = session:check_all_enemies_defeated(false)
    assert(later.ok and not later.all_defeated and later.story == nil, "a dropped request is not retried")
end

-- The two reward-chest scripts reach $C9 SetChestOpenScript1 and refuse it by name.
local function assert_chest_refusal(filesystem, rom, area, flags)
    local app = Activation.new_session(filesystem, rom)
    for index, value in pairs(flags) do assert(app.progression:set_script_flag(index, value).ok) end
    local story = app.room_session.scripts.rooms[area.z * 16 + area.x + 1].all_enemies_defeated_story
    local started = app:start_room_story(app.room_session.current, story)
    assert(started.ok, started.error)
    local ok, message = pcall(finish_story, app)
    assert(not ok and tostring(message):find("room story opcode $c9 at $" .. string.format("%x",
        root(story).unsupported.at) .. " is not ported (guest handler $", 1, true),
        string.format("(%d,%d)'s defeated script must refuse $C9 by name, got %s", area.x, area.z, tostring(message)))
end

function Selftest.run(filesystem, rom)
    local music67 = assert_exit(filesystem, rom, { x = 6, z = 7 }, { x = 6, z = 6 }, false)
    assert_exit(filesystem, rom, { x = 6, z = 7 }, { x = 6, z = 6 }, true)
    local music73 = assert_exit(filesystem, rom, { x = 7, z = 3 }, { x = 7, z = 4 }, false)
    local returning = assert_cleared_on_kill(filesystem, rom)
    assert_defeated_story(filesystem, rom)
    assert_dropped_while_running(filesystem, rom)
    assert_chest_refusal(filesystem, rom, { x = 13, z = 10 }, { [13] = true, [120] = false })
    assert_chest_refusal(filesystem, rom, { x = 15, z = 2 }, {})
    print(string.format("quest areas: exit music %d at (6,7) and %d at (7,3) before the neighbour loads; "
        .. "last kill marks (7,5) cleared and flag 7 holds on return (%d actors); (9,8) $00F7 runs once; "
        .. "(13,10) and (15,2) refuse $C9", music67, music73, returning))
    return true
end

return Selftest
