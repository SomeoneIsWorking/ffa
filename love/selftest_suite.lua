-- The self-contained self-tests: modules that need no fixture from love/selftest.lua's
-- world/synthetic-ROM scaffolding. love/selftest.lua owns the scaffolding and calls run()
-- once with the two fixtures its remaining tail still needs.

local Suite = {}

local MODULES = {
    "love.assets.player_selftest",
    "love.app_selftest",
    "love.game.attack_dispatch_lifecycle_selftest",
    "love.game.menu_dispatch_latency_selftest",
    "love.game.player_shield_contact_session_selftest",
    "love.game.script_npc_movement_selftest",
    "love.game.attack_selftests",
    "love.game.room_npc_selftest",
    "love.game.attack_magic_selftest",
    "love.game.npc_spawn_state_selftest",
    "love.game.room_npc_lifecycle_selftest",
    "love.game.room_cleared_history_selftest",
    "love.game.room_enemy_census_selftest",
    "love.game.room_passive_respawn_selftest",
    "love.game.room_art_runtime_selftest",
    "love.game.player_form_selftest",
    "love.game.player_hurt_selftest",
    "love.game.player_shield_contact_reaction_selftest",
    "love.game.room_story_visual_effects_selftest",
    "love.game.room_load_sequence_selftest",
    "love.game.room_story_player_step_selftest",
    "love.game.room_setup_runtime_selftest",
    "love.game.room_story_runner_selftest",
    "love.game.room_story_opcode_selftest",
    "love.game.room_story_session_selftest",
    "love.game.room_touch_trigger_selftest",
    "love.game.room_door_selftest",
    "love.game.player_script_touch_selftest",
    "love.app.chest_session_selftest",
    "love.game.npc_behavior_selftest",
    -- The four owners whose differentials are registered as gate entries. Each is fixture-free.
    "love.game.dmg_synth_selftest",
    "love.game.audio_selftest",
    "love.game.audio_session_selftest",
    "love.game.audio_restore_selftest",
    "love.game.attack_object_state_selftest",
    "love.game.npc_actor_runtime_selftest",
    "love.game.npc_damage_recovery_selftest",
    "love.game.new_game_state_selftest",
    "love.game.player_status_consequence_selftest",
    "love.game.save_contract_selftest",
    "love.render.status_palette_render_selftest",
    "love.game.title_screen_selftest",
    "love.game.title_art_selftest",
    "love.game.level_up_fanfare_selftest",
    "love.game.save_controller_selftest",
    "love.game.spell_effects_selftest",
    "love.game.oam_flip_and_projection_selftest",
    "love.game.npc_action_family_selftest",
    "love.render.diorama_presentation_selftest",
    "love.render.sun_shadow_selftest",
    "love.render.minimal_hud_selftest",
    "love.app.settings_selftest",
    "love.app.options_menu_selftest",
    "love.app.touch_controls_selftest",
    "love.app.camera_lean_selftest",
}

function Suite.module_names()
    local names = {}
    for index, name in ipairs(MODULES) do
        names[index] = name
    end
    return names
end

-- `fixtures` supplies the two arguments the fixture-dependent modules take, keyed by module
-- name, so adding a module here never reaches back into selftest.lua's locals.
function Suite.run(fixtures)
    local supplied = fixtures or {}
    for _, name in ipairs(MODULES) do
        local arguments = supplied[name]
        if arguments == nil then
            assert(require(name).run(), name .. " failed")
        else
            assert(require(name).run(table.unpack(arguments)), name .. " failed")
        end
    end
    return true
end

return Suite