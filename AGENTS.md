# ffa

`docs/orientation.md` describes how the code is wired: the data flow, where each thing lives, the
coordinate and atlas conventions, the fixtures, and the traps. Read it instead of re-deriving the
layout from `main.cpp`, and keep it current when a seam moves.

## Guest execution

FFA does not use a dynarec: the embedded SameBoy core is the maintained interpreter behind the C++
development oracle and diagnostic tools. There is no offline guest-code translator, generated guest
corpus, or static guest execution product. The interpreter is a development oracle, not the native
gameplay implementation.

## Native remake owners

- `game/native_simulation` is the one authority for FFA-faithful gameplay state and fixed-step
  rules; `world/authored_world_geometry` owns checked-in hand-authored terrain, floors, and climbs;
  `app/native_game_session` composes them with input, rendering, and saves.
- FFA and AoM executables are oracles only and never run in the shipping native session. The FFA
  ROM is presentation data (room/player art), never a source of 3D geometry; it may be opened during
  native initialization/provisioning to decode those assets. Gameplay state and the authored world
  use no AoM or DX inputs.
- Rendering peers: `app/window` (OS window/events), `render/camera_rig` (game state to pose),
  `render/camera_view` (pose to one shared basis), `app/rom_room_scene` (a static room's FFA art),
  `app/native_authored_world` (native terrain/scene assembly), `app/connected_world` (bounded
  map-space streaming set), `render/lighting` (the one light direction/projection),
  `render/shadow_map` (its depth pass), `render/diorama` (GPU resources and passes). Camera policy,
  world assembly, lighting policy, and UI state stay out of the GPU renderer and the entry point.

## LÖVE host

The maintained LÖVE fork is the only native product host; its built executable is used for launch,
headless tests, and capture, and no other LÖVE build serves as a test engine. Root `main.lua` is the
thin entry point; `love/app.lua` composes lifecycle and fixed-step scheduling, `love/input.lua` owns
OS key translation, `love/game` owns ported deterministic rules, `love/world` owns the shared
authored terrain source, and `love/render` owns the 3D static scene, depth-tested opaque FFA sprite
geometry, shared projection, and UI adapters. Each ported rule is compared against the C++/SameBoy
oracle before it is treated as faithful.

## Ground truth and checks

- The disassembly is the address ground truth. `scripts/build-rom.sh` must print `byte-identical`
  before any address, symbol or offset is trusted; `gate 2 SKIPPED` is not a pass. Re-run it when
  the submodule pin moves.
- `render_room` (`tools/extract/`) verifies extraction only and is not the game view;
  `scripts/check-extract.sh` compares it pixel for pixel against SameBoy's own picture.
- The player supplies the ROM (and `ffa-dx.ips`) at runtime via `FFA_ROM`, `.env`, `--rom`, the
  first-launch picker or a drop-in. `data/generated/` is a gitignored private cache.
- Lucent debug channels: `boot`, `cpu`, `ppu`, `extract`, `render`, `audio`
  (`FFA_LUCENT_DEBUG=boot,cpu,render` or `all`).

## Build and test

```sh
CXX=clang++ cmake -S . -B build -G Ninja
CCACHE_DIR=build/ccache cmake --build build
ctest --test-dir build -E tidy && ./build/ffa --selftest   # focused tests (<1s)
ctest --test-dir build                                      # includes clang-tidy (~45s)
uv run --frozen python scripts/verify.py                    # full verifier, configure to tidy
```

Requires C++23 (Clang 20+), clang-format, clang-tidy, SDL3 3.4+, CMake 3.24+.
