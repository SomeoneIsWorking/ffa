-- Quest areas through the shipping App: leaving an area runs its exit script (N+1) before the next
-- area loads, and killing its last enemy marks it cleared and runs its all-enemies-defeated script (N+2).
local App = require("love.app")
local Scripts = require("love.assets.room_scripts")
local Activation = require("love.app.room_story_activation_selftest")
local RoomSession = require("love.app.room_session")
local ObjectTouch = require("love.app.object_touch")
local PlayerForm = require("love.game.player_form")
local ScriptedChest = require("love.app.scripted_chest")
local RoomFlow = require("love.app.room_flow")

local Selftest = {}

local function tick(app)
    app:update(App.FIXED_STEP_SECONDS)
end

local function in_room(app, room)
    local active = app.room_session.active_room
    return active.x == room.x and active.z == room.z
end

local function record(app, room)
    return app.room_session:record({ x = room.x, z = room.z })
end

local function root(story)
    return story.programs[story.source.rom_offset]
end

local finish_story = Activation.finish_story

local function enter(filesystem, rom, area)
    local app = Activation.new_session(filesystem, rom)
    app.simulation.position = assert(Activation.floor_in(app.world, area.x, area.z))
    local activated = RoomFlow.activate(app, true)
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
        target.pending_damage, target.damage_timer, target.behavior_delay = 0x8000 + target.current_hp, 1, 1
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
    local story = app.room_session:record({ x = 9, z = 8 }).all_enemies_defeated_story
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

-- 00:291A: while a script runs, such as that of a chest the last enemy leaves, nobody is counted; the area's script follows.
local function assert_waits_for_running_script(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local session = app.room_session
    session.current.all_enemies_defeated_story = session:record({ x = 9, z = 8 }).all_enemies_defeated_story
    for _, entry in ipairs(app.targets) do
        entry.active = false
        assert(app.room_npc_lifecycle:commit_death(entry.object_id, { ok = true, converted = false }).ok)
    end
    local waiting = session:check_all_enemies_defeated(true)
    assert(waiting.ok and not waiting.all_defeated and session.history.bytes[1] < 0x80 and session.census.living > 0,
        "nobody is counted while a script runs")
    local later = session:check_all_enemies_defeated(false)
    assert(later.ok and later.all_defeated and later.story and session.history.bytes[1] >= 0x80,
        "the area's script follows the one that ran")
end

-- The two reward-chest scripts put a chest down ($C9, $FD); its touch runs the script $C9 named, which
-- pays out and leaves an empty chest ($AF).
local function assert_reward_chest(filesystem, rom, area, flags)
    local app = Activation.new_session(filesystem, rom)
    for index, value in pairs(flags) do assert(app.progression:set_script_flag(index, value).ok) end
    local story = app.room_session:record({ x = area.x, z = area.z }).all_enemies_defeated_story
    local started = RoomFlow.start_story(app, app.room_session.current, story)
    assert(started.ok, started.error)
    finish_story(app)
    local chest
    for _, entry in ipairs(app.targets) do
        if ScriptedChest.SLOT_OF_SCRIPT[entry.definition.script_index] then chest = entry end
    end
    assert(chest and app.chest_scripts[1], string.format("(%d,%d)'s script put no chest down", area.x, area.z))
    local chests = #app.chests
    local opened = ObjectTouch.start_script(app, chest, 1)
    assert(opened.ok and opened.started, opened.error)
    local events = app.room_story_events.events
    finish_story(app)
    assert(events and not chest.active and #app.chests == chests + 1 and app.touched_object_id == nil
        and app.chests[#app.chests].actor_id == 0x0F, "the opened chest must become an empty one")
    return app.chest_scripts[1]
end

-- In a doorway at the picture's edge the 8 px grid's nearest place is outside the room: the touch still faces the two off.
local function assert_doorway_touch()
    local function source(position) return { x = position.x * 16, y = position.z * 16 } end
    local world = {
        room_position = function() return { x = 0, z = 0 } end,
        source_pixel_position = function(_, position) return source(position) end,
        position_from_source = function(_, _, at)
            return at.x < 160 and { x = at.x / 16, y = 0, z = at.y / 16 } or nil
        end,
    }
    local target = { object_id = 7, active = true, collision_flags = 0x80, direction = 1,
        position = { x = 142 / 16, y = 0, z = 4 } }
    local idle = { is_active = function() return false end }
    local app = { world = world, room_session = { runner = idle },
        room_npc_lifecycle = { collision_targets = function() return { target } end },
        simulation = { form = PlayerForm.NORMAL, facing = "west", position = { x = 156 / 16, y = 0, z = 4 },
            place = function() error("the player was placed outside its room") end } }
    local touched = ObjectTouch.after_move(app, { x = 157 / 16, y = 0, z = 4 }, true)
    assert(touched.ok and touched.touched, touched.error or "the doorway's step does not touch")
    assert(target.position.x * 16 == 144 and target.direction == 1, "the object does not face the player in the doorway")
end

function Selftest.run(filesystem, rom)
    assert_doorway_touch()
    local music67 = assert_exit(filesystem, rom, { x = 6, z = 7 }, { x = 6, z = 6 }, false)
    assert_exit(filesystem, rom, { x = 6, z = 7 }, { x = 6, z = 6 }, true)
    local music73 = assert_exit(filesystem, rom, { x = 7, z = 3 }, { x = 7, z = 4 }, false)
    local returning = assert_cleared_on_kill(filesystem, rom)
    assert_defeated_story(filesystem, rom)
    assert_waits_for_running_script(filesystem, rom)
    local first = assert_reward_chest(filesystem, rom, { x = 13, z = 10 }, { [13] = true, [120] = false })
    local second = assert_reward_chest(filesystem, rom, { x = 15, z = 2 }, {})
    print(string.format("quest areas: exit music %d at (6,7) and %d at (7,3) before the neighbour loads; "
        .. "last kill marks (7,5) cleared and flag 7 holds on return (%d actors); (9,8) $00F7 runs once; "
        .. "(13,10) and (15,2) put down chests that run $%04X and $%04X", music67, music73, returning, first, second))
    return true
end

return Selftest
