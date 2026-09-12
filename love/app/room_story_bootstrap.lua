local RoomStoryEvents = require("love.game.room_story_events")
local RoomStoryRunner = require("love.game.room_story_runner")
local RoomStorySession = require("love.game.room_story_session")
local RoomStorySpawns = require("love.game.room_story_spawns")
local RoomStoryPlayerStep = require("love.game.room_story_player_step")

local Bootstrap = {}

function Bootstrap.start(app, current, facing_index)
    if not current.story_source or not current.story_programs
        or not current.story_programs[current.story_source.rom_offset] then
        return { ok = true, started = false }
    end
    local story_spawns, spawn_error = RoomStorySpawns.new(app.room_session.spawns,
        app.room_session.npcs, current.lifecycle, current.map_collision, current.room,
        app.simulation, app.world, app.random_state,
        function(spawn_types)
            current.spawn_types = spawn_types
            return app.npc_runtime:set_room_spawn_types(spawn_types)
        end,
        function(entry)
            return app.npc_runtime:add_target(entry)
        end)
    if not story_spawns then return { ok = false, error = spawn_error } end
    local function set_room_tile(command)
        if not app.room_art_runtime then
            return { ok = false, error = "room story room-tile operation has no art runtime" }
        end
        local changed = app.room_art_runtime:set_tile(current.room.x, current.room.z,
            command.x, command.y, command.tile)
        if changed.ok then app.map_art = changed.art end
        return changed
    end
    local player_step, player_step_error = RoomStoryPlayerStep.new(app.simulation, app.world)
    if not player_step then return { ok = false, error = player_step_error } end
    local events = RoomStoryEvents.new(app.progression, app.inventory, app.player_status,
        story_spawns, set_room_tile, function() return player_step:start() end,
        function() return player_step:tick() end,
        function() return app.simulation:set_form("chocobo") end)
    local runner = RoomStoryRunner.new(current.story_programs, events)
    if runner.error ~= "" then return { ok = false, error = runner.error } end
    local session, session_error = RoomStorySession.new(app.world, app.simulation,
        app.message_controller, runner)
    if not session then return { ok = false, error = session_error } end
    local started = session:start(current.story_source, facing_index[app.simulation.facing])
    if not started.ok then return started end
    return { ok = true, started = true, session = session, events = events }
end

return Bootstrap
