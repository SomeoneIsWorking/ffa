#!/usr/bin/env python3
"""Check the LÖVE2D migration seam and run its Lua selftest."""

from __future__ import annotations

from pathlib import Path
import os
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bootstrap
from tools import capture_scene


ROOT = Path(__file__).resolve().parents[1]
LUA_FILES = (
    "love/app_selftest.lua",
    "main.lua",
    "love/app/render_capture.lua",
    "conf.lua",
    "love/app.lua",
    "love/app/attack_launch.lua",
    "love/app/frame_view.lua",
    "love/app/gameplay_tick.lua",
    "love/app/modal_ladder.lua",
    "love/app/player_status_flow.lua",
    "love/app/room_flow.lua",
    "love/app/session_lifecycle.lua",
    "love/app/probe.lua",
    "love/app/probe_selftest.lua",
    "love/app/rom_setup.lua",
    "love/app/rom_setup_selftest.lua",
    "love/app/chest_session.lua",
    "love/app/chest_session_selftest.lua",
    "love/app/chest_bootstrap.lua",
    "love/app/room_story_bootstrap.lua",
    "love/app/room_session.lua",
    "love/app/world_map_install.lua",
    "love/app/room_session_selftest.lua",
    "love/app/room_story_activation_selftest.lua",
    "love/app/authored_reach_pilot_walkable.lua",
    "love/app/authored_reach_selftest.lua",
    "love/app/hillside_walk_selftest.lua",
    "love/app/stage_design_selftest.lua",
    "love/app/quest_area_selftest.lua",
    "love/app/passive_respawn_selftest.lua",
    "love/assets/player.lua",
    "love/assets/player_selftest.lua",
    "love/assets/rom_source.lua",
    "love/assets/rom_archive.lua",
    "love/assets/rom_archive_selftest.lua",
    "love/assets/rom_store.lua",
    "love/assets/item_tables.lua",
    "love/assets/vendor_inventories.lua",
    "love/game/vendor.lua",
    "love/game/shop_window.lua",
    "love/game/shop_window_selftest.lua",
    "love/app/object_touch.lua",
    "love/app/shop_talk_selftest.lua",
    "love/game/player_script_touch_selftest.lua",
    "love/game/npc_behavior_selftest.lua",
    "love/assets/progression.lua",
    "love/assets/attack.lua",
    "love/assets/map_header.lua",
    "love/assets/map_collision.lua",
    "love/assets/map_art.lua",
    "love/assets/map_art_selftest.lua",
    "love/assets/ffa_text_codes.lua",
    "love/assets/hud_tiles.lua",
    "love/assets/tile_2bpp.lua",
    "love/assets/script_pointers.lua",
    "love/assets/room_scripts.lua",
    "love/assets/room_setup_program.lua",
    "love/assets/room_setup_program_selftest.lua",
    "love/assets/room_story_program.lua",
    "love/assets/room_story_program_selftest.lua",
    "love/assets/npc_spawn.lua",
    "love/assets/npc_spawnable_assets.lua",
    "love/assets/npc.lua",
    "love/assets/npc_roster.lua",
    "love/assets/death_chest_assets.lua",
    "love/assets/projectile.lua",
    "love/assets/equipment.lua",
    "love/assets/apu_program.lua",
    "love/game/audio.lua",
    "love/game/audio_session.lua",
    "love/game/audio_session_selftest.lua",
    "love/game/audio_restore_selftest.lua",
    "love/game/channel1_restore.lua",
    "love/game/music_player.lua",
    "love/game/music_state.lua",
    "love/game/music_voice.lua",

    "love/assets/music_program.lua",

    "love/game/audio_selftest.lua",
    "love/game/dmg_synth.lua",
    "love/game/new_game_state.lua",
    "love/game/title_screen.lua",
    "love/game/title_screen_selftest.lua",
    "love/app/session_bootstrap.lua",
    "love/game/player_status_consequence_selftest.lua",
    "love/game/save_contract_selftest.lua",

    "love/game/new_game_state_selftest.lua",
    "love/input.lua",
    "love/game/simulation.lua",
    "love/game/navigation_reach.lua",
    "love/game/player_form.lua",
    "love/game/player_form_selftest.lua",
    "love/game/room_story_visual_effects.lua",
    "love/game/room_story_visual_effects_selftest.lua",
    "love/game/navigation_selftest.lua",
    "love/game/attack.lua",
    "love/game/active_attack.lua",
    "love/game/attack_object_state_selftest.lua",
    "love/game/attack_record_placement.lua",
    "love/game/attack_record_placement_selftest.lua",
    "love/game/attack_selftests.lua",
    "love/game/attack_magic_selftest.lua",
    "love/game/magic_damage.lua",
    "love/game/magic_damage_selftest.lua",
    "love/game/attack_object_tile_collision.lua",
    "love/game/attack_object_tile_collision_selftest.lua",
    "love/game/object_collision_mode.lua",
    "love/game/room_tile_mutation.lua",
    "love/game/actor_walkability_selftest.lua",
    "love/game/room_spawn_counts.lua",
    "love/game/room_spawn_coordinates.lua",
    "love/game/room_npc_spawns.lua",
    "love/game/room_npc_context.lua",
    "love/game/room_setup_runtime.lua",
    "love/game/room_setup_runtime_selftest.lua",
    "love/game/room_story_runner.lua",
    "love/game/room_story_runner_selftest.lua",
    "love/game/room_story_opcode_selftest.lua",
    "love/game/room_story_special_effect.lua",
    "love/game/room_story_special_effect_selftest.lua",
    "love/game/npc_action_family_selftest.lua",
    "love/game/room_story_events.lua",
    "love/game/room_story_session.lua",
    "love/game/room_story_session_selftest.lua",
    "love/game/room_story_spawns.lua",
    "love/game/room_story_spawns_selftest.lua",
    "love/game/room_art_runtime.lua",
    "love/game/room_art_runtime_selftest.lua",
    "love/oracle/consumable_item.lua",
    "love/oracle/npc_action.lua",
    "love/oracle/npc_damage_recovery.lua",
    "love/oracle/npc_death_reward.lua",
    "love/oracle/npc_status_effect.lua",
    "love/oracle/player_shield_contact.lua",
    "love/oracle/player_attack.lua",
    "love/oracle/sfx_registers.lua",
    "love/oracle/new_game_state.lua",
    "love/oracle/music_registers.lua",
    "love/oracle/player_status_consequence.lua",
    "love/oracle/save_contract.lua",

    "love/game/room_story_player_step.lua",
    "love/game/room_story_player_step_selftest.lua",
    "love/game/room_story_visual_effects.lua",
    "love/game/room_story_visual_effects_selftest.lua",
    "love/game/room_spawn_placement.lua",
    "love/game/room_spawn_transaction.lua",
    "love/game/room_npc_roster.lua",
    "love/game/npc_spawn_state.lua",
    "love/game/npc_spawn_state_selftest.lua",
    "love/game/room_object_slots.lua",
    "love/game/room_object_collision.lua",
    "love/game/player_script_touch.lua",
    "love/game/death_chest.lua",
    "love/game/room_npc_lifecycle.lua",
    "love/game/room_npc_lifecycle_selftest.lua",
    "love/game/room_cleared_history.lua",
    "love/game/room_cleared_history_selftest.lua",
    "love/game/room_enemy_census.lua",
    "love/game/room_enemy_census_selftest.lua",
    "love/game/room_passive_respawn.lua",
    "love/game/room_passive_respawn_selftest.lua",
    "love/game/room_npc_selftest.lua",
    "love/game/attack_runtime.lua",
    "love/game/npc_runtime.lua",
    "love/game/npc_actor.lua",
    "love/game/npc_actor_runtime_selftest.lua",
    "love/game/npc_damage_recovery_selftest.lua",

    "love/game/npc_action.lua",
    "love/game/npc_collision_adapter.lua",
    "love/game/npc_object_jump_profiles.lua",
    "love/game/npc_object_jump.lua",
    "love/game/npc_object_jump_handler.lua",
    "love/game/npc_cadenced_motion.lua",
    "love/game/npc_melee_motion.lua",
    "love/game/npc_behavior.lua",
    "love/game/npc_projectile.lua",
    "love/game/player_hit_damage.lua",
    "love/game/projectile_damage.lua",
    "love/game/projectile_runtime.lua",
    "love/game/player_shield_block.lua",
    "love/game/player_shield_contact_reaction.lua",
    "love/game/player_shield_contact_reaction_selftest.lua",
    "love/game/player_status.lua",
    "love/game/player_status_selftest.lua",
    "love/game/inventory.lua",
    "love/game/progression.lua",
    "love/game/level_up.lua",
    "love/game/level_up_window.lua",    "love/game/level_up_fanfare_selftest.lua",
    "love/game/oam_flip_and_projection_selftest.lua",

    "love/game/level_up_selftest.lua",
    "love/game/level_up_window_selftest.lua",
    "love/game/window_transition.lua",
    "love/game/message_decoder.lua",
    "love/game/message_controller.lua",
    "love/game/message_selftest.lua",
    "love/game/npc_chest_script_runner.lua",
    "love/game/npc_chest_script_runner_selftest.lua",
    "love/game/death_chest_conversion.lua",
    "love/game/death_chest_position.lua",
    "love/game/death_chest_selftest.lua",
    "love/render/message.lua",
    "love/render/ffa_font.lua",
    "love/render/ffa_ui_atlas.lua",
    "love/render/ffa_window.lua",
    "love/render/ffa_hud_selftest.lua",
    "love/render/status_hud.lua",
    "love/render/status_palette.lua",
    "love/render/status_palette_render_selftest.lua",
    "love/render/will_bar.lua",
    "love/assets/npc_chest_scripts.lua",
    "love/assets/npc_chest_scripts_selftest.lua",
    "love/game/npc_death_rewards.lua",
    "love/game/script_flag_conditions.lua",
    "love/game/script_events.lua",
    "love/game/progression_selftest.lua",
    "love/game/player_vitals.lua",
    "love/game/player_mana.lua",
    "love/game/player_stats.lua",
    "love/game/will_charge.lua",
    "love/game/stat_buff.lua",
    "love/game/item_effects.lua",
    "love/game/spell_effects.lua",
    "love/game/spell_effects_selftest.lua",
    "love/game/save_controller_selftest.lua",
    "love/game/npc_status_effects.lua",
    "love/game/player_effects.lua",
    "love/game/save_codec.lua",
    "love/game/save_store.lua",
    "love/game/save_controller.lua",
    "love/game/session_snapshot.lua",
    "love/game/native_menu.lua",
    "love/render/native_menu.lua",
    "love/render/level_up.lua",
    "love/game/status_infliction.lua",
    "love/game/player_combat.lua",
    "love/game/random.lua",
    "love/game/collision_direction.lua",
    "love/game/combat.lua",
    "love/game/weapon_damage.lua",
    "love/game/target.lua",
    "love/game/damage_reaction.lua",
    "love/game/npc_motion.lua",
    "love/world/terrain.lua",
    "love/world/stage.lua",
    "love/world/stage_records.lua",
    "love/world/world_maps.lua",
    "love/world/walkability.lua",
    "love/world/support_geometry.lua",
    "love/world/support_geometry_selftest.lua",
    "love/world/terrain_climb_selftest.lua",
    "love/world/actors.lua",
    "love/world/props.lua",
    "love/world/prop_collision.lua",
    "love/render/diorama.lua",
    "love/render/diorama_selftest.lua",
    "love/render/projection.lua",
    "love/render/mesh_geometry.lua",
    "love/render/prop_geometry.lua",
    "love/render/terrain_geometry.lua",
    "love/render/terrain_art_geometry.lua",
    "love/render/terrain_art_gpu.lua",
    "love/render/stage_art.lua",
    "love/render/stage_chasm.lua",
    "love/render/stage_fringe.lua",
    "love/render/stage_room.lua",
    "love/render/stage_town.lua",
    "love/render/stage_geometry.lua",
    "love/render/stage_gpu.lua",
    "love/render/stage_grove.lua",
    "love/render/stage_gangway.lua",
    "love/render/stage_highland.lua",
    "love/render/stage_forest.lua",
    "love/render/stage_marsh.lua",
    "love/render/stage_mire.lua",
    "love/render/stage_moat.lua",
    "love/render/stage_shore.lua",
    "love/render/stage_models.lua",
    "love/render/stage_furniture.lua",
    "love/render/stage_castle.lua",
    "love/render/stage_palace.lua",
    "love/render/stage_sands.lua",
    "love/render/stage_skull.lua",
    "love/render/stage_snow.lua",
    "love/render/stage_village.lua",
    "love/render/stage_cave.lua",
    "love/render/stage_footbridge.lua",
    "love/render/stage_frost.lua",
    "love/render/stage_water.lua",
    "love/render/terrain_art_selftest.lua",
    "love/render/static_scene_gpu.lua",
    "love/render/world_mesh_gpu.lua",
    "love/render/sprite_geometry.lua",
    "love/render/sprite_geometry_selftest.lua",
    "love/render/sprite_gpu.lua",
    "love/render/player.lua",
    "love/render/palette.lua",
    "love/render/rom_setup.lua",
    "love/render/status.lua",
    "love/selftest.lua",
    "love/npc_behavior_selftest.lua",
    "love/selftest_suite.lua",
    "love/save_selftest.lua",
)
DEFAULT_LINE_LIMIT = 700
# Ratchets below the default; they only shrink.
LINE_LIMITS = {
    "love/app.lua": 300,
}


def main() -> int:
    missing = [path for path in LUA_FILES if not (ROOT / path).is_file()]
    if missing:
        print("LÖVE project check failed; missing: " + ", ".join(missing), file=sys.stderr)
        return 1
    oversized = []
    for path in LUA_FILES:
        line_count = len((ROOT / path).read_text(encoding="utf-8").splitlines())
        limit = LINE_LIMITS.get(path, DEFAULT_LINE_LIMIT)
        if line_count > limit:
            oversized.append(f"{path}: {line_count} lines exceeds {limit}")
    if oversized:
        print("LÖVE project structure check failed:", file=sys.stderr)
        print("\n".join(oversized), file=sys.stderr)
        return 1
    lua = shutil.which("luajit") or shutil.which("lua")
    if lua is None:
        print("LÖVE project check blocked: luajit or lua is required for the migration selftest", file=sys.stderr)
        return 2
    result = subprocess.run([lua, "love/selftest.lua"], cwd=ROOT, check=False, text=True)
    if result.returncode != 0:
        return result.returncode
    fork = bootstrap.find_love(None, ROOT)
    if fork is None:
        bootstrap.print_missing_love()
        return 2
    windowless_env = os.environ.copy()
    windowless_env.pop("DISPLAY", None)
    windowless_env.pop("WAYLAND_DISPLAY", None)
    windowless_env["SDL_VIDEODRIVER"] = "invalid"
    windowless_env["SDL_AUDIODRIVER"] = "invalid"
    smoke = subprocess.run(
        [str(fork), "--headless", str(ROOT), "--engine-smoke"],
        cwd=ROOT, env=windowless_env, check=False, timeout=30, text=True,
    )
    if smoke.returncode != 0:
        print(f"LÖVE fork windowless smoke failed with exit {smoke.returncode}", file=sys.stderr)
        return smoke.returncode
    capture_status = capture_scene.check()
    if capture_status != 0:
        return capture_status
    print("LÖVE project check: Lua selftest, maintained-fork windowless engine smoke and hidden scene capture passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
