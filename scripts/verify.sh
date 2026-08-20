#!/usr/bin/env bash
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD_DIR="${REPO_DIR}/build-clang"
readonly CACHE_DIR="${REPO_DIR}/scratch/ccache"
cd "${REPO_DIR}"

command -v clang++ >/dev/null || { echo "clang++ is required" >&2; exit 1; }
command -v clang-format >/dev/null || { echo "clang-format is required" >&2; exit 1; }

tidy=""
if command -v clang-tidy >/dev/null 2>&1; then
    tidy="$(command -v clang-tidy)"
elif [[ -x /usr/lib64/rocm/llvm/bin/clang-tidy ]]; then
    tidy=/usr/lib64/rocm/llvm/bin/clang-tidy
fi
[[ -n "${tidy}" ]] || { echo "clang-tidy is required" >&2; exit 1; }

sources=(
    src/app/control_panel.cpp src/app/control_panel.h src/app/control_state.h
    src/app/live_palette.cpp src/app/live_palette.h
    src/app/live_tile_atlas.cpp src/app/live_tile_atlas.h
    src/app/rml_renderer.cpp src/app/rml_renderer.h src/app/window.cpp src/app/window.h
    src/gb/machine.h src/hooks/overrides.h src/main.cpp src/render/camera_rig.cpp
    src/render/camera_rig.h src/render/diorama.h
    src/world/diorama_mesh.cpp src/world/diorama_mesh.h src/world/metatile_shapes.cpp
    src/world/metatile_shapes.h src/world/room_scene_geometry.cpp src/world/room_scene_geometry.h
    src/world/room_scenes.cpp src/world/room_scenes.h
    src/world/vox_model.h src/world/voxel_surface_mesh.cpp src/world/voxel_surface_mesh.h
    tests/app_tests.cpp tests/room_scene_geometry_tests.cpp tests/voxel_surface_tests.cpp
    tests/world_tests.cpp
)
clang-format --dry-run --Werror "${sources[@]}"
python3 tools/check_structure.py
python3 tools/extract/tile_look.py --selftest
python3 tools/extract/world_census.py --selftest

CXX=clang++ cmake -S . -B "${BUILD_DIR}" -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo
CCACHE_DIR="${CACHE_DIR}" cmake --build "${BUILD_DIR}" -j"$(nproc)"
ctest --test-dir "${BUILD_DIR}" --output-on-failure
"${BUILD_DIR}/ffa" --selftest

"${tidy}" -p "${BUILD_DIR}" \
    src/app/control_panel.cpp src/app/live_palette.cpp src/app/live_tile_atlas.cpp \
    src/app/rml_renderer.cpp src/app/window.cpp src/main.cpp \
    src/render/camera_rig.cpp src/world/diorama_mesh.cpp src/world/metatile_shapes.cpp \
    src/world/room_scene_geometry.cpp src/world/room_scenes.cpp src/world/vox_model.cpp \
    src/world/voxel_surface_mesh.cpp tests/app_tests.cpp tests/room_scene_geometry_tests.cpp \
    tests/voxel_surface_tests.cpp tests/world_tests.cpp
