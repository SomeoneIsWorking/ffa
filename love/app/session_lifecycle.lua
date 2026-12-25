-- Installs, tears down and restores the live session. love/app/session_bootstrap.lua builds the player
-- owners from the canonical new-game projection; this module puts them in the App, binds the long-lived
-- runtimes to them, activates the area around the spawn, and restores a save into the same session.
local AttackEffects = require("love.app.attack_effects")
local RoomDoor = require("love.app.room_door")
local PlayerAttack = require("love.app.player_attack")
local PlayerHurt = require("love.game.player_hurt")
local Opening = require("love.app.opening")
local RoomFlow = require("love.app.room_flow")
local SessionBootstrap = require("love.app.session_bootstrap")
local SaveResume = require("love.app.save_resume")
local SessionSnapshot = require("love.game.session_snapshot")
local ShieldContactSession = require("love.game.player_shield_contact_session")
local Simulation = require("love.game.simulation")
local Walkability = require("love.world.walkability")
local WorldMapInstall = require("love.app.world_map_install")

local SessionLifecycle = {}

-- Everything a live session owns. The startup path clears it before a decision exists and the
-- failed-load path clears it again, so a session is never half-installed and drawable.
function SessionLifecycle.clear(app)
    PlayerAttack.stop(app)
    app.simulation, app.actors, app.targets, app.chests = nil, {}, {}, {}
    app.room_npc_lifecycle, app.room_session, app.chest_session = nil, nil, nil
    app.room_story_session, app.room_story_events, app.room_story_visual_effects = nil, nil, nil
    app.level_up, app.last_level_up, app.player_effects = nil, nil, nil
    app.player_combat, app.inventory, app.progression = nil, nil, nil
    app.player_vitals, app.player_mana, app.player_stats, app.will_charge = nil, nil, nil, nil
    app.random_state, app.accumulator = nil, 0
    app.player_hurt = PlayerHurt.new()
    app.chest_scripts, app.touched_object_id, app.reset_requested = {}, nil, false
    app.next_room = nil -- wNextRoomOverride
    app.boss_fight, app.name_entry, app.curtain, app.queued_story, app.map_overview = nil, nil, false, nil, nil
    app.message_controller:set_names(nil, nil)
    app.player_object, app.shield_contact, app.last_shield_contact = nil, nil, nil
    app.projectile_runtime:clear()
    if app.shop_window then app.shop_window:close() end
end

-- $C8 ResetGame's FullReset, once the tick that asked for it is over: silence and the title screen.
function SessionLifecycle.reset(app)
    if not app.reset_requested then return false end
    SessionLifecycle.clear(app)
    app.message_controller:reset()
    assert(app.audio_session:music_request(0).ok)
    SessionLifecycle.open_title(app)
    return true
end

-- The title screen with its song: startTitleScreenMusicScript 02:7b9c is sSET_MUSIC 1. A new game keeps it until its own script asks for
-- another.
function SessionLifecycle.open_title(app)
    assert(app.audio_session:music_request(1).ok)
    app.title_screen:open()
end

-- The one path from a decision to a live session. The canonical new-game owner installs every
-- player owner, the room session binds to those owners, and the authored room activates around the
-- player's spawn. Nothing here restates a startup value: the projection is the authority.
function SessionLifecycle.start_new_game(app)
    local started, start_error = SessionBootstrap.start(app)
    if not started then return { ok = false, error = start_error } end
    app.player_combat, app.inventory, app.progression = started.combat, started.inventory, started.progression
    app.level_up, app.player_vitals, app.player_mana = started.level_up, started.vitals, started.mana
    app.player_stats, app.player_status, app.will_charge = started.stats, started.status, started.will
    app.random_state, app.player_effects, app.room_session = started.random_state,
        started.player_effects, started.room_session
    app.attack_runtime:configure(started.combat, started.random_state,
        function(anchor) return app.world:source_pixel_position(anchor) end,
        function(flags, source, anchor, animation)
            return app.attack_collision:probe(flags, source, anchor, animation)
        end,
        function(request_id) return app.audio_session:sound_effect(request_id) end,
        AttackEffects.hooks(app))
    app.attack_runtime:set_frames(function(frame_type) return app.attack_animations.frames[frame_type] end,
        app.attack_animations.homing_patterns)
    app.projectile_runtime:configure(app.projectile_definitions, app.world, app.random_state,
        app.player_combat, app.prop_collision,
        function(request_id) return app.audio_session:sound_effect(request_id) end)
    app.player_menu:set_inventory(app.inventory)
    app.shop_window:bind(app.inventory, app.progression)
    app.simulation = Simulation.new(app.world_maps.spawn, app.world, app.prop_collision)
    -- `poses`/`status` are render handles, not state: the sprite set and the authoritative
    -- wPlayerSpecialFlags owner, both minted once per new game and restored in place on load. Without the
    -- status handle the Moogle pose family and the Dark palette are unselectable.
    app.simulation.poses, app.simulation.status = app.player_poses, app.player_status
    -- The player's body object record and the composed shield-contact pass. The guest runs
    -- checkNpcsForCollisions from moveObject ($0988), so the record must exist before the first movement.
    local body = ShieldContactSession.new_player_object(app.simulation.position)
    assert(body.ok, body.error)
    app.player_object = body.record
    assert(ShieldContactSession.face(app.player_object, app.simulation.facing).ok)
    app.shield_contact = ShieldContactSession.new(app.player_object,
        Walkability.step_query(app.world, app.prop_collision),
        function(position) return app.world:source_pixel_position(position) end)
    app.last_shield_contact = nil
    WorldMapInstall.install(app, app.world_maps:entry(app.world_maps.spawn.map))
    local activated = RoomFlow.activate(app, true)
    if not activated.ok then
        SessionLifecycle.clear(app)
        return { ok = false, error = activated.error }
    end
    return { ok = true, kind = "new_game", projection = started.projection }
end

-- New Game enters the canonical projection. Load enters it and then restores the chosen slot through
-- the transactional controller, so a refused load leaves the title screen rather than a world that
-- does not match the save the player asked for.
function SessionLifecycle.start(app, choice)
    local started = SessionLifecycle.start_new_game(app)
    if not started.ok then return started end
    if choice.kind ~= "load" then
        local opened = Opening.available(app) and Opening.start(app) or started
        if not opened.ok then
            SessionLifecycle.clear(app)
            return opened
        end
        return started
    end
    local loaded = app.save_controller:execute("load", choice.slot)
    if not loaded.ok then
        SessionLifecycle.clear(app)
        return { ok = false, error = loaded.error }
    end
    return { ok = true, kind = "load", slot = choice.slot }
end

-- The save controller's restore: the snapshot's owners, its map's world, the area under the player and
-- the doorway it stands in.
function SessionLifecycle.restore_save(app, snapshot)
    if app.room_session and RoomFlow.script_running(app) then
        return { ok = false, error = "cannot load during an active room script" }
    end
    local restored = SessionSnapshot.restore(app, snapshot)
    if not restored.ok or not app.room_session then return restored end
    local activated = SaveResume.prepare(app, snapshot)
    if activated.ok then
        WorldMapInstall.install(app, app.room_session:enter_map(snapshot.map))
        activated = RoomFlow.activate(app, true)
    end
    if activated.ok then activated = SaveResume.finish(app, snapshot) end
    if activated.ok then activated = RoomDoor.restore_doorway(app) end
    if not activated.ok then
        app.error_message = activated.error
        app.simulation = nil
    end
    return activated
end

return SessionLifecycle
