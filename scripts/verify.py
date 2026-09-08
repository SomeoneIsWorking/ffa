#!/usr/bin/env python3
"""Run the complete first-party verification gate with the Clang toolchain."""

from __future__ import annotations

import os
import pathlib
import shutil
import subprocess
import sys


REPO = pathlib.Path(__file__).resolve().parent.parent
BUILD = REPO / "build"
CACHE = BUILD / "ccache"
FORMAT_PATHS = (
    "src/probe/autopilot.cpp",
    "src/probe/autopilot.h",
    "src/core/dmg_palette.cpp",
    "src/core/dmg_palette.h",
    "src/core/rom_source.cpp",
    "src/core/rom_source.h",
    "src/app/control_panel.cpp",
    "src/app/control_panel.h",
    "src/app/control_state.h",
    "src/app/live_scene.cpp",
    "src/app/live_scene.h",
    "src/app/native_obj_atlas.cpp",
    "src/app/native_obj_atlas.h",
    "src/app/native_obj_atlas_checkpoint.cpp",
    "src/app/native_game_session.cpp",
    "src/app/native_game_session.h",
    "src/app/native_player_presentation.cpp",
    "src/app/native_player_presentation.h",
    "src/app/native_reference_palette.cpp",
    "src/app/native_reference_palette.h",
    "src/app/native_world_window.cpp",
    "src/app/native_world_window.h",
    "src/app/native_authored_world.cpp",
    "src/app/native_authored_world.h",
    "src/app/native_world_probe_main.cpp",
    "src/app/new_game_state_oracle_main.cpp",
    "src/app/player_attack_oracle_main.cpp",
    "src/app/npc_action_oracle_main.cpp",
    "src/app/npc_damage_recovery_oracle_main.cpp",
    "src/app/consumable_item_oracle_main.cpp",
    "src/app/npc_status_effect_oracle_main.cpp",
    "src/app/player_status_consequence_oracle_main.cpp",
    "src/app/sfx_register_oracle_main.cpp",
    "src/app/music_register_oracle_main.cpp",
    "src/app/npc_death_reward_oracle_main.cpp",
    "src/app/player_shield_contact_oracle_main.cpp",
    "src/app/level_up_lifecycle_oracle_main.cpp",
    "src/app/native_obj_palette.cpp",
    "src/app/native_obj_palette.h",
    "src/app/native_obj_palette_checkpoint.cpp",
    "src/app/native_world_navigation.cpp",
    "src/app/native_world_navigation.h",
    "src/app/player_input.cpp",
    "src/app/player_input.h",
    "src/app/rom_room_scene.cpp",
    "src/app/rom_room_scene.h",
    "src/app/rml_renderer.cpp",
    "src/app/rml_renderer.h",
    "src/app/scene_assets.cpp",
    "src/app/scene_assets.h",
    "src/app/window.cpp",
    "src/app/window.h",
    "src/game/native_simulation.cpp",
    "src/game/native_simulation.h",
    "src/game/native_combat.cpp",
    "src/game/native_combat.h",
    "src/game/native_attack.cpp",
    "src/game/native_attack.h",
    "src/game/facing.h",
    "src/game/state.h",
    "src/game/timing.h",
    "src/gb/machine.h",
    "src/gb/machine.cpp",
    "src/hooks/npc_action_fixture.cpp",
    "src/hooks/npc_action_fixture.h",
    "src/hooks/overrides.h",
    "src/probe/npc_action_trace.cpp",
    "src/probe/npc_action_trace.h",
    "src/main.cpp",
    "src/render/camera_rig.cpp",
    "src/render/camera_rig.h",
    "src/render/diorama.h",
    "src/world/diorama_mesh.cpp",
    "src/world/diorama_mesh.h",
    "src/world/aom_world_geometry.cpp",
    "src/world/aom_world_geometry.h",
    "src/world/aom_world_render_mesh.cpp",
    "src/world/aom_world_render_mesh.h",
    "src/world/authored_world_geometry.cpp",
    "src/world/authored_world_geometry.h",
    "src/world/native_world_geometry.h",
    "src/world/metatile_shapes.cpp",
    "src/world/metatile_shapes.h",
    "src/world/room_scene_geometry.cpp",
    "src/world/room_scene_geometry.h",
    "src/world/room_scenes.cpp",
    "src/world/room_scenes.h",
    "src/world/terrain_layout.cpp",
    "src/world/terrain_layout.h",
    "src/world/terrain_layout_library.cpp",
    "src/world/terrain_layout_parser.h",
    "src/world/terrain_layout_runtime.cpp",
    "src/world/terrain_wall_geometry.cpp",
    "src/world/terrain_wall_geometry.h",
    "src/world/vox_model.h",
    "src/world/voxel_scale.h",
    "src/world/voxel_surface_mesh.cpp",
    "src/world/voxel_surface_mesh.h",
    "tests/app_tests.cpp",
    "tests/autopilot_tests.cpp",
    "tests/aom_world_geometry_tests.cpp",
    "tests/authored_world_geometry_tests.cpp",
    "tests/core_tests.cpp",
    "tests/gb_tests.cpp",
    "tests/native_player_presentation_tests.cpp",
    "tests/native_reference_palette_tests.cpp",
    "tests/native_combat_tests.cpp",
    "tests/native_attack_tests.cpp",
    "tests/native_simulation_tests.cpp",
    "tests/room_patterns_tests.cpp",
    "tests/room_scene_geometry_tests.cpp",
    "tests/voxel_surface_tests.cpp",
    "tests/world_tests.cpp",
)
TIDY_PATHS = tuple(path for path in FORMAT_PATHS if pathlib.Path(path).suffix == ".cpp")


def require(name: str, alternatives: tuple[pathlib.Path, ...] = ()) -> str:
    found = shutil.which(name)
    if found:
        return found
    for candidate in alternatives:
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    raise SystemExit(f"{name} is required")


def checked_paths(relative_paths: tuple[str, ...]) -> list[pathlib.Path]:
    paths = [REPO / path for path in relative_paths]
    missing = [path.relative_to(REPO) for path in paths if not path.is_file()]
    if missing:
        raise SystemExit("verification list names missing file(s): " + ", ".join(map(str, missing)))
    return paths


def run(args: list[str | pathlib.Path], *, env: dict[str, str] | None = None) -> None:
    display = " ".join(str(arg) for arg in args)
    print(f"+ {display}", flush=True)
    subprocess.run([str(arg) for arg in args], cwd=REPO, env=env, check=True)


def main() -> int:
    clangxx = require("clang++")
    clang_format = require("clang-format")
    clang_tidy = require("clang-tidy", (pathlib.Path("/usr/lib64/rocm/llvm/bin/clang-tidy"),))
    sources = checked_paths(FORMAT_PATHS)

    run([clang_format, "--dry-run", "--Werror", *sources])
    run([sys.executable, "tools/clean_build.py", "--selftest"])
    run([sys.executable, "tools/check_structure.py"])
    run([sys.executable, "tools/project_state.py", "--root", "."])
    run([sys.executable, "tools/check_bootstrap.py"])
    run([sys.executable, "tools/check_love_project.py"])
    run([sys.executable, "tools/extract/tile_look.py", "--selftest"])
    run([sys.executable, "tools/extract/check_vram_screen.py", "--selftest"])
    run([sys.executable, "tools/extract/check_ppu_capture.py", "--selftest"])
    run([sys.executable, "tools/extract/contact_sheet.py", "--selftest"])
    run([sys.executable, "tools/extract/world_census.py", "--selftest"])
    run([sys.executable, "tools/derive_ffa_terrain.py", "--selftest"])
    run([sys.executable, "tools/generate_ffa_world_terrain.py", "--selftest"])
    run([sys.executable, "tools/geometry_preview.py", "--selftest"])
    run([sys.executable, "tools/render_aom_connected_map.py", "--selftest"])
    run([sys.executable, "tools/compare_world_geometry.py", "--selftest"])
    run([sys.executable, "tools/import_aom_world.py", "--selftest"])
    run([sys.executable, "tools/compare_aom_world_cache.py", "--selftest"])
    run([sys.executable, "tools/validate_native_world_manifest.py", "--selftest"])
    run([sys.executable, "tools/check_player_shield_contact_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_player_attack_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_npc_damage_recovery_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_level_up_lifecycle_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_npc_death_reward_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_consumable_item_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_npc_status_effect_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_player_status_consequence_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_sfx_register_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_music_register_oracle.py", "--selftest"])
    run([sys.executable, "tools/check_godot_project.py"])

    configure_env = os.environ.copy()
    configure_env["CXX"] = clangxx
    configure_args: list[str | pathlib.Path] = [
        "cmake",
        "-S",
        ".",
        "-B",
        BUILD,
        "-G",
        "Ninja",
        "-DCMAKE_BUILD_TYPE=RelWithDebInfo",
        f"-DPython3_EXECUTABLE={sys.executable}",
    ]
    run(configure_args, env=configure_env)
    build_env = os.environ.copy()
    build_env["CCACHE_DIR"] = str(CACHE)
    run(["cmake", "--build", BUILD, f"-j{os.cpu_count() or 1}"], env=build_env)
    run([sys.executable, "tools/check_new_game_state_oracle.py"])
    run([sys.executable, "tools/check_npc_action_oracle.py"])
    run([sys.executable, "tools/check_npc_damage_recovery_oracle.py"])
    run([sys.executable, "tools/check_player_attack_oracle.py"])
    run([sys.executable, "tools/check_player_shield_contact_oracle.py"])
    run([sys.executable, "tools/check_level_up_lifecycle_oracle.py"])
    run([sys.executable, "tools/check_npc_death_reward_oracle.py"])
    run([sys.executable, "tools/check_consumable_item_oracle.py"])
    run([sys.executable, "tools/check_npc_status_effect_oracle.py"])
    run([sys.executable, "tools/check_player_status_consequence_oracle.py"])
    run([sys.executable, "tools/check_sfx_register_oracle.py"])
    run([sys.executable, "tools/check_music_register_oracle.py"])
    run(["ctest", "--test-dir", BUILD, "--output-on-failure"])
    run([BUILD / "ffa", "--selftest"])

    translation_units = checked_paths(TIDY_PATHS)
    run([clang_tidy, "-p", BUILD, *translation_units])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
