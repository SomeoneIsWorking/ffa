local AttackAssets = require("love.assets.attack")
local RoomStoryEvents = require("love.game.room_story_events")
local RoomStoryMovement = require("love.app.room_story_movement")
local RoomStoryRunner = require("love.game.room_story_runner")
local RoomStorySession = require("love.game.room_story_session")
local RoomStorySpawns = require("love.game.room_story_spawns")
local RoomStorySpecialEffect = require("love.game.room_story_special_effect")
local RoomStoryPlayerStep = require("love.game.room_story_player_step")
local RoomStoryVisualEffects = require("love.game.room_story_visual_effects")
local RoomTileMutation = require("love.game.room_tile_mutation")

local Bootstrap = {}

-- Starts one of the area's stories (entry, exit or all-enemies-defeated) in that area's context.
function Bootstrap.start(app, current, story, facing_index)
    local source, programs = story.source, story.programs
    if type(source) ~= "table" or type(programs) ~= "table" then
        return { ok = false, error = "room story bootstrap requires a story source and its programs" }
    end
    local story_spawns, spawn_error = RoomStorySpawns.new(current.spawns,
        app.room_session.npcs, current.lifecycle, app.prop_collision, current.room,
        app.simulation, app.world, app.random_state,
        function(spawn_types)
            current.spawn_types = spawn_types
            return app.npc_runtime:set_room_spawn_types(spawn_types)
        end,
        function(entry)
            return app.npc_runtime:attach_actor(entry)
        end)
    if not story_spawns then return { ok = false, error = spawn_error } end
    local function set_room_tile(command)
        if not app.room_art_runtime then
            return { ok = false, error = "room story room-tile operation has no art runtime" }
        end
        local changed = RoomTileMutation.apply(app.room_art_runtime,
            app.map_collision and app.map_collision.metatile_attributes, app.world, current.room, command)
        if changed.ok then app.map_art = changed.art end
        return changed
    end
    local player_step, player_step_error = RoomStoryPlayerStep.new(app.simulation, app.world)
    if not player_step then return { ok = false, error = player_step_error } end
    local visual_effects = RoomStoryVisualEffects.new()
    local function visual_effect(command)
        if command.op == "tick_visual_effect" then return visual_effects:tick() end
        if command.op == "fade_to_black" then return visual_effects:start_fade_to_black() end
        if command.op == "flash_screen" then return visual_effects:start_flash_screen() end
        if command.op == "shake_screen" then return visual_effects:start_shake_screen() end
        return { ok = false, error = "unknown room story visual effect " .. tostring(command.op) }
    end
    -- The guest's script-driven NPC movement: checkForFollower, scriptObjectBehaviorMove and the
    -- bank03 objectBehaviorMove behind them. Its seams are the host's -- the live NPC runtime by
    -- runtime record, the follower predicate, the authored floor under a step and the source-pixel
    -- projection -- so the movement owner holds the queue and nothing else.
    local npc_movement, npc_movement_error = RoomStoryMovement.from_room(app, current)
    if not npc_movement then return { ok = false, error = npc_movement_error } end
    -- $BA launches into the player's own attack table; its frames come from attackFrames in the ROM.
    local special_effect = RoomStorySpecialEffect.new(app.attack_runtime,
        function(frame_type) return AttackAssets.decode_animation_frame(app.rom_bytes, frame_type) end,
        current.room)
    local events = RoomStoryEvents.new(app.progression, app.inventory, app.player_status,
        story_spawns, set_room_tile, function() return player_step:start() end,
        function() return player_step:tick() end,
        function(command)
            local form = command.op == "player_on_chocobot" and "chocobot" or "chocobo"
            return app.simulation:set_form(form)
        end,
        visual_effect, app.audio_session, app.player_vitals, app.player_mana, app.random_state,
        npc_movement, special_effect)
    local runner = RoomStoryRunner.new(programs, events)
    if runner.error ~= "" then return { ok = false, error = runner.error } end
    local session, session_error = RoomStorySession.new(app.world, app.simulation,
        app.message_controller, runner)
    if not session then return { ok = false, error = session_error } end
    local started = session:start(source, facing_index[app.simulation.facing])
    if not started.ok then return started end
    return { ok = true, started = true, session = session, events = events,
        visual_effects = visual_effects, npc_movement = npc_movement }
end

return Bootstrap
