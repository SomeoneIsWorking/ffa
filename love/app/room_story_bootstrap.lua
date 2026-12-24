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
local PictureRoom = require("love.app.picture_room")
local RoomArea = require("love.app.room_area")
local RoomDoor = require("love.app.room_door")
local RoomLoad = require("love.app.room_load")
local StoryOperations = require("love.app.story_operations")
local RoomLoadSequence = require("love.game.room_load_sequence")

local Bootstrap = {}

-- The owners bound to the room a story runs in: NPC table and spawns, room tiles, script NPC movement
-- and the $BA anchor. An offstage area has no room, so it has none of them.
function Bootstrap.area_owners(app, current)
    if not current.room then
        return { set_room_tile = function(command) return PictureRoom.set_tile(app, command) end }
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
    if not story_spawns then return nil, spawn_error end
    local function set_room_tile(command)
        if not app.room_art_runtime then
            return { ok = false, error = "room story room-tile operation has no art runtime" }
        end
        return RoomTileMutation.apply(app.room_art_runtime,
            app.map_collision and app.map_collision.metatile_attributes, app.world, current.room, command)
    end
    -- The guest's script-driven NPC movement: checkForFollower, scriptObjectBehaviorMove and the
    -- bank03 objectBehaviorMove behind them. Its seams are the host's -- the live NPC runtime by
    -- runtime record, the follower predicate, the authored floor under a step and the source-pixel
    -- projection -- so the movement owner holds the queue and nothing else.
    local npc_movement, npc_movement_error = RoomStoryMovement.from_room(app, current)
    if not npc_movement then return nil, npc_movement_error end
    -- $BA launches into the player's own attack table; its frames come from attackFrames in the ROM.
    local special_effect = RoomStorySpecialEffect.new(app.attack_runtime,
        function(frame_type) return AttackAssets.decode_animation_frame(app.rom_bytes, frame_type) end,
        current.room)
    return { story_spawns = story_spawns, set_room_tile = set_room_tile, npc_movement = npc_movement,
        special_effect = special_effect, door = function(command) return RoomDoor.execute(app, command) end }
end

-- Starts a story in the area's context: one of its own (entry, exit or all-enemies-defeated) with the
-- room-script trigger `C = $C9`, or a touch script with the trigger its probe hands over.
function Bootstrap.start(app, current, story, facing_index, trigger)
    local source, programs = story.source, story.programs
    if type(source) ~= "table" or type(programs) ~= "table" then
        return { ok = false, error = "room story bootstrap requires a story source and its programs" }
    end
    local area, area_error = Bootstrap.area_owners(app, current)
    if not area then return { ok = false, error = area_error } end
    local player_step, player_step_error = RoomStoryPlayerStep.new(app.simulation, app.world)
    if not player_step then return { ok = false, error = player_step_error } end
    -- The palettes and LCDC effect outlive a script: one may fade out for the next to fade in.
    local visual_effects = app.room_story_visual_effects or RoomStoryVisualEffects.new()
    local function visual_effect(command)
        if command.op == "tick_visual_effect" then return visual_effects:tick() end
        if command.op == "fade_to_black" then return visual_effects:start_fade_to_black() end
        if command.op == "fade_to_normal" then return visual_effects:start_fade_to_normal() end
        if command.op == "flash_screen" then return visual_effects:start_flash_screen() end
        if command.op == "shake_screen" then return visual_effects:start_shake_screen() end
        return { ok = false, error = "unknown room story visual effect " .. tostring(command.op) }
    end
    local events, operations
    local function bind_area(area_current, keep_movement)
        local moved, moved_error = Bootstrap.area_owners(app, area_current)
        if not moved then return { ok = false, error = moved_error } end
        if keep_movement then moved.npc_movement = operations.movement end
        events:bind_area(moved.story_spawns, moved.set_room_tile, moved.npc_movement, moved.special_effect,
            moved.door)
        operations.movement = moved.npc_movement
        return { ok = true }
    end
    -- The load moves the script to the target room, so its area-bound owners follow it there.
    local function place(command)
        local placed = RoomLoad.place(app, command)
        if not placed.ok then return placed end
        local bound = bind_area(placed.current)
        if not bound.ok then return bound end
        return placed
    end
    -- $EC populates the current room and hands its entry story to the runner as a call frame. $ED and $EE
    -- hand over the room's exit script N+1 and all-killed script N+2, which populate nothing.
    local function run_room_script(command)
        if command.op ~= "run_room_script" then
            local room = app.room_session.active_room
            local record = room and app.room_session:record(room)
            if not record then return { ok = false, error = command.op .. " has no authored room record" } end
            return { ok = true, story = command.op == "run_exit_script" and record.exit_story
                or command.op == "run_all_killed_script" and record.all_enemies_defeated_story or nil }
        end
        local ran = app.room_session:run_room_script(app.simulation.position)
        if not ran.ok then return ran end
        local installed = RoomArea.install(app, ran.current)
        if not installed.ok then return installed end
        local bound = bind_area(ran.current, true)
        if not bound.ok then return bound end
        return { ok = true, story = ran.story }
    end
    local room_load, room_load_error = RoomLoadSequence.new(visual_effects, place,
        function(request) return app.audio_session:sound_effect(request) end)
    if not room_load then return { ok = false, error = room_load_error } end
    events = RoomStoryEvents.new(app.progression, app.inventory, app.player_status,
        area.story_spawns, area.set_room_tile, function() return player_step:start(false) end,
        function() return player_step:tick() end,
        function(command)
            return operations:mount(command.op == "player_on_chocobot" and "chocobot" or "chocobo")
        end,
        visual_effect, app.audio_session, app.player_vitals, app.player_mana, app.random_state,
        area.npc_movement, area.special_effect, room_load, run_room_script, app.room_session.history)
    operations = StoryOperations.new(app, visual_effects, bind_area)
    operations.movement = area.npc_movement
    events:bind_host(operations)
    events:bind_area(area.story_spawns, area.set_room_tile, area.npc_movement, area.special_effect, area.door)
    local runner = RoomStoryRunner.new(programs, events)
    if runner.error ~= "" then return { ok = false, error = runner.error } end
    local session, session_error = RoomStorySession.new(app.world, app.simulation,
        app.message_controller, runner, app.shop_window)
    if not session then return { ok = false, error = session_error } end
    -- getPlayerDirection's bits: east 1, west 2, north 4, south 8.
    local started = session:start(source, trigger or { player_facing = 2 ^ facing_index[app.simulation.facing],
        collision_flags = RoomStorySession.TRIGGER_COLLISION_FLAGS })
    if not started.ok then return started end
    return { ok = true, started = true, session = session, events = events,
        visual_effects = visual_effects, npc_movement = area.npc_movement }
end

return Bootstrap
