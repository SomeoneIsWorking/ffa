#!/usr/bin/env python3
"""Load the Godot project and fail on script errors without opening a window."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import sys


def godot_candidates() -> list[Path]:
    candidates: list[Path] = []
    configured = os.environ.get("GODOT_BIN")
    if configured:
        candidates.append(Path(configured).expanduser())
    preferred_dev = Path.home() / "dev" / "Godot_v4.6.2-stable_mono_linux_x86_64"
    if preferred_dev.is_dir():
        candidates.extend(sorted(preferred_dev.glob("Godot*")))
    dev_root = Path.home() / "dev"
    if dev_root.is_dir():
        for path in sorted(dev_root.glob("Godot*/Godot*")):
            candidates.append(path)
    for name in ("godot", "godot4"):
        resolved = shutil.which(name)
        if resolved:
            candidates.append(Path(resolved))
    return candidates


def find_godot() -> Path | None:
    seen: set[Path] = set()
    for candidate in godot_candidates():
        resolved = candidate.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        if resolved.is_file() and os.access(resolved, os.X_OK):
            return resolved
    return None


def has_script_error(output: str) -> bool:
    return "SCRIPT ERROR" in output or "Parse Error" in output


def main() -> int:
    if has_script_error("3 checks, 0 failed") or not all(
        has_script_error(message) for message in ("SCRIPT ERROR: invalid call", "Parse Error: bad type")
    ):
        raise RuntimeError("Godot diagnostic selftest failed: clean/error outputs were not distinguished")
    godot = find_godot()
    if godot is None:
        print("Godot 4 executable not found.", file=sys.stderr)
        print("Set GODOT_BIN to a Godot 4 executable or install it with:", file=sys.stderr)
        if sys.platform == "darwin":
            print("  brew install --cask godot", file=sys.stderr)
        elif sys.platform.startswith("linux"):
            print("  sudo dnf install godot", file=sys.stderr)
            print("  # Debian/Ubuntu alternative: sudo apt install godot", file=sys.stderr)
        elif sys.platform == "win32":
            print("  winget install GodotEngine.GodotEngine", file=sys.stderr)
        return 2

    project_root = Path(__file__).resolve().parents[1]
    command = [str(godot), "--headless", "--path", str(project_root), "--editor", "--quit"]
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    output = result.stdout + result.stderr
    if result.returncode != 0 or has_script_error(output):
        print(f"Godot project check failed using {godot}", file=sys.stderr)
        print(output, file=sys.stderr)
        return result.returncode or 1
    print(f"Godot project check: editor load passed using {godot}")

    scripts = (
        "res://godot/audio/ffa_apu_sfx_decoder_self_test.gd",
        "res://godot/audio/ffa_apu_sfx_synthesizer_self_test.gd",
        "res://godot/audio/ffa_apu_music_decoder_self_test.gd",
        "res://godot/audio/ffa_apu_music_sequencer_self_test.gd",
        "res://godot/audio/ffa_apu_music_synthesizer_self_test.gd",
        "res://godot/assets/ffa_asset_self_test.gd",
        "res://godot/assets/ffa_asset_cache_self_test.gd",
        "res://godot/assets/ffa_rom_setup_self_test.gd",
        "res://godot/assets/ffa_npc_self_test.gd",
        "res://godot/assets/ffa_projectile_self_test.gd",
        "res://godot/assets/ffa_font_decoder_self_test.gd",
        "res://godot/assets/ffa_item_decoder_self_test.gd",
        "res://godot/assets/ffa_progression_decoder_self_test.gd",
        "res://godot/assets/ffa_map00_room_script_decoder_self_test.gd",
        "res://godot/assets/ffa_npc_chest_script_decoder_self_test.gd",
        "res://godot/app/npc_billboard_self_test.gd",
        "res://godot/app/native_will_bar_self_test.gd",
        "res://godot/app/native_ffa_window_self_test.gd",
        "res://godot/app/native_modal_presentation_self_test.gd",
        "res://godot/app/native_level_up_session_self_test.gd",
        "res://godot/app/native_music_session_self_test.gd",
        "res://godot/game/ffa_window_transition_self_test.gd",
        "res://godot/game/level_up_window_sequence_self_test.gd",
        "res://godot/game/self_test.gd",
        "res://godot/game/rabite_behavior_self_test.gd",
        "res://godot/game/will_charge_self_test.gd",
        "res://godot/game/ffa_random_self_test.gd",
        "res://godot/game/new_game_state_self_test.gd",
        "res://godot/game/inventory_self_test.gd",
        "res://godot/game/item_effects_self_test.gd",
        "res://godot/game/native_player_effects_self_test.gd",
        "res://godot/game/npc_status_effects_self_test.gd",
        "res://godot/game/player_stat_buff_self_test.gd",
        "res://godot/game/native_menu_self_test.gd",
        "res://godot/game/native_startup_menu_self_test.gd",
        "res://godot/game/native_save_controller_self_test.gd",
        "res://godot/game/spell_effects_self_test.gd",
        "res://godot/game/enemy_contact_damage_self_test.gd",
        "res://godot/game/player_shield_block_self_test.gd",
        "res://godot/game/player_shield_contact_reaction_self_test.gd",
        "res://godot/game/npc_action_dispatcher_self_test.gd",
        "res://godot/game/npc_step_motion_self_test.gd",
        "res://godot/game/native_npc_actor_self_test.gd",
        "res://godot/game/npc_damage_reaction_self_test.gd",
        "res://godot/game/native_npc_roster_self_test.gd",
        "res://godot/game/native_npc_runtime_factory_self_test.gd",
        "res://godot/game/room_object_slots_self_test.gd",
        "res://godot/game/room_object_collision_self_test.gd",
        "res://godot/game/player_script_touch_self_test.gd",
        "res://godot/game/native_death_chest_self_test.gd",
        "res://godot/app/native_room_npc_roster_self_test.gd",
        "res://godot/game/npc_spawn_state_self_test.gd",
        "res://godot/game/native_room_npc_spawns_self_test.gd",
        "res://godot/game/native_room_npc_context_self_test.gd",
        "res://godot/game/native_room_spawn_coordinates_self_test.gd",
        "res://godot/game/native_room_spawn_counts_self_test.gd",
        "res://godot/game/native_room_spawn_placement_self_test.gd",
        "res://godot/game/npc_death_rewards_self_test.gd",
        "res://godot/game/death_chest_conversion_self_test.gd",
        "res://godot/game/native_npc_chest_script_runner_self_test.gd",
        "res://godot/game/ffa_message_decoder_self_test.gd",
        "res://godot/app/native_message_controller_self_test.gd",
        "res://godot/game/ffa_player_combat_inputs_self_test.gd",
        "res://godot/game/player_vitals_self_test.gd",
        "res://godot/game/player_mana_self_test.gd",
        "res://godot/game/player_status_self_test.gd",
        "res://godot/game/player_status_runtime_self_test.gd",
        "res://godot/game/player_status_infliction_self_test.gd",
        "res://godot/game/status_infliction_session_self_test.gd",
        "res://godot/game/player_status_presentation_self_test.gd",
        "res://godot/game/progression_state_self_test.gd",
        "res://godot/game/level_up_state_self_test.gd",
        "res://godot/app/native_level_up_overlay_self_test.gd",
        "res://godot/game/native_script_events_self_test.gd",
        "res://godot/game/native_authored_event_runner_self_test.gd",
        "res://godot/game/npc_collision_adapter_self_test.gd",
        "res://godot/game/npc_high_motion_self_test.gd",
        "res://godot/game/session_self_test.gd",
        "res://godot/app/native_game_shell_self_test.gd",
        "res://godot/game/target_state_self_test.gd",
        "res://godot/game/weapon_damage_resolver_self_test.gd",
        "res://godot/game/magic_damage_resolver_self_test.gd",
        "res://godot/game/fire_spell_hit_self_test.gd",
        "res://godot/game/native_repeated_attack_self_test.gd",
        "res://godot/game/player_attack_objects_self_test.gd",
        "res://godot/game/steerable_attack_self_test.gd",
        "res://godot/game/standing_sword_special_self_test.gd",
        "res://godot/app/native_attack_step_self_test.gd",
        "res://godot/app/native_attack_session_self_test.gd",
        "res://godot/game/attack_object_screen_bounds_self_test.gd",
        "res://godot/world/authored_world_topology_self_test.gd",
        "res://godot/world/authored_event_triggers_self_test.gd",
        "res://godot/world/authored_voxel_props_self_test.gd",
        "res://godot/world/authored_voxel_prop_collision_self_test.gd",
        "res://godot/editor/terrain_inspection_overlay_self_test.gd",
    )
    for script in scripts:
        test = subprocess.run(
            [str(godot), "--headless", "--path", str(project_root), "--script", script],
            capture_output=True,
            text=True,
            check=False,
        )
        if test.returncode != 0 or has_script_error(test.stdout + test.stderr):
            print(f"Godot self-test failed: {script}", file=sys.stderr)
            print(test.stdout + test.stderr, file=sys.stderr)
            return test.returncode or 1
        print(f"Godot self-test passed: {script}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
