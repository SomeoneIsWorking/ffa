# ffa — project directives

Durable rules only. Findings go to the registries, not here.

## Start here, every session

```sh
python3 tools/info.py brief <words>      # one query across claims, instruments, issues, codemap, frontier
python3 tools/re_frontier.py next        # the RE step that is actually ready
```

- `docs/orientation.md` — **how the code is wired**: the data flow, where each thing lives, the
  coordinate and atlas conventions, the fixtures, and the traps. Read it instead of re-deriving the
  layout from `main.cpp`. Keep it current when a seam moves.
- `docs/codemap.md` — what exists, per subsystem. Update it in the SAME commit that changes one.
- `docs/re-frontier.md` — ordered RE steps: what is real vs `⛔ hack`. Work the step `next` names.
- `docs/info/` — claims (with falsifiers) and instruments (with proof they can show the other answer).
- `docs/issues/` — past bugs and dead ends. Search before re-deriving.

## Hard rules

**Guest execution policy.** FFA is a low-power-console exception to the portfolio's dynarec
default: the embedded SameBoy core is the maintained interpreter used by the C++ development oracle
and diagnostic tools. This project has no offline guest-code translator, generated guest corpus, or
static guest execution product. The interpreter is not the Godot shipping session and must not be
mistaken for native gameplay implementation.

**The native remake has one state authority.** `game/native_simulation` owns FFA-faithful gameplay
state and fixed-step rules; `world/authored_world_geometry` owns checked-in hand-authored terrain,
floors, and climbs; `app/native_game_session` composes them with input, rendering, and saves. FFA
and AoM executables are oracles only and never run in the shipping native session. The native
world's FFA ROM dependency is presentation data (room/player art), never a source of 3D geometry.
It may be opened during native initialization/provisioning to decode those assets; the gameplay state
and authored world do not use AoM or DX inputs.
Following FFA's composition contract, the host entry point wires these peers and does not absorb
their implementations.

**Godot is retained source, not active work.** Do not launch, test, extend, or use it as a
second product; port remaining behavior into LÖVE and compare with the C++/SameBoy oracle.
`project.godot` and
`godot/game.tscn` own the verified reference scene, while `godot/main.tscn` owns the editor preview;
`godot/app/native_game_shell.gd` composes the pre-game lifecycle, startup state/overlay, and the
process-held session without absorbing gameplay or persistence mechanics; `godot/world` owns the editor/runtime representation of the
hand-authored 1/16-lattice terrain and prop occupancy; `godot/editor` owns inspection and authoring controls; and
FFA-derived simulation/assets are separate gameplay/presentation owners: `godot/app/physical_input.gd`
translates OS keys, `godot/game` owns fixed-step/player/attack/first-hit/inventory/item-effect/spell/mana/status/progression/menu state, and `godot/assets`
owns FFA selection, transactional private storage, initialization-time decoding, and the versioned
source-identified asset bundle, including item/spell/equipment and XP/growth tables. The session
consumes that bundle and never retains raw ROM bytes. The current C++/SDL path remains the verified migration oracle
until the LÖVE2D scene has the complete simulation and user-facing play path. The editor may read and
write the existing `.terrain` source files. `godot/world/authored_voxel_prop_collision.gd` owns
the separate occupancy-based obstruction query shared by native player/NPC stepping; it does not
alter authored floor heights. The Godot reference scene may open the supplied FFA ROM
during initialization to prepare presentation assets; AoM and DX inputs remain offline development
references and are never opened by the Godot runtime.
`godot/app/native_room_npc_lifecycle.gd` owns source-room NPC activation/lifetime from the world
position seam; the session composes it and never substitutes `native-actors.txt` for production.
`godot/audio` owns source-program decoding, native DMG synthesis, and Godot playback; the session
may issue semantic SFX/music requests but never executes a guest machine to produce shipping audio.
`godot/game/ffa_window_transition.gd` owns source-timed window row state; app overlays only draw its
visible source-row range, following FFA's separation of document state from window rendering.
`godot/game/npc_damage_reaction.gd` owns pure hit/recovery transitions, while the NPC actor applies
their position, direction, collision-class, and deferred-HP events. `npc_step_motion.gd` owns the
grid-aligned forward/backward step; physical object stride is independent of NPC behavior cadence.
Attack-object collision events are emitted at source placement updates, separately from retained
render probes; an attack-wide hit latch must not substitute for per-NPC recovery.
`godot/game/attack_record_placement.gd` owns normal-record source placement and tile preflight;
attack-object dispatch owns slot lifetime, while moving and target-relative states own their distinct placement routes.
`godot/game/standing_sword_special.gd` owns the held-A special lifetime independently of attack slots;
`godot/app/native_attack_step.gd` publishes launch/continuation hits and completion, and continuation audio. Launch
publishes its first record separately and never consumes a second executor update in that frame.
Player dispatch state, not only object presence, determines whether continuation work remains.

**The maintained LÖVE fork is the only native product host.** Use its built executable for
launch, headless tests, and offscreen capture; do not use stock LÖVE as a second test engine.
The repository-root `main.lua` is the thin LÖVE
entry point; `love/app.lua` composes lifecycle and fixed-step scheduling, `love/input.lua` owns OS
key translation, `love/game` owns ported deterministic rules, `love/world` owns the shared authored
terrain source, and `love/render` owns the 3D static scene, depth-tested opaque FFA sprite geometry,
shared projection, and UI adapters. These modules are the
first source-preserving migration slice. They may not duplicate gameplay policy from `godot/game`;
each ported rule must be compared against the existing C++/SameBoy oracle
before the reference owner is retired. Capability coverage and remaining gaps belong in
`docs/project-state.md`.

**Host rendering follows FFA's ownership boundaries.** `app/window` owns
OS window/event presentation, `render/camera_rig` turns game state into a pose,
`render/camera_view` resolves that pose into one shared basis, `app/rom_room_scene` reconstructs a
static room's FFA art, `app/native_authored_world` owns native terrain/scene assembly,
`app/connected_world` owns the bounded map-space streaming set, and
`render/lighting` owns the one light direction/projection, `render/shadow_map` owns its depth pass,
and `render/diorama` composes GPU resources and passes. Keep these as peers; do not move camera
policy, world assembly, lighting policy, or UI state into the GPU renderer or the host entry point.

**The disassembly is the address ground truth, and the gate proves it applies.** Run
`scripts/build-rom.sh` before trusting any address, symbol or offset. It must print
`byte-identical`; `gate 2 SKIPPED` is not a pass. If the submodule pin moves, re-run it and
re-confirm claim C001.

**Never commit game content.** No ROM, no IPS, no extracted graphics, audio, text or map data. The
player supplies both files at runtime via env/`.env`/drop-in. `data/generated/` is a private cache
and is gitignored. Grep the staged set before committing.

**Never fake a mechanism's output.** No magic offset, no hardcoded expected value, no placeholder
standing in for RE that is not done. If a shortcut is genuinely needed, mark the step `⛔ hack` in
the frontier and say so — an unrecorded hack makes a broken port look finished.

**Every diagnostic through lucent, channel-gated.** `lucent::info/warn/error` for what a normal run
should print; `lucent::debug("channel", …)` for what is shown only when asked. Channels: `boot`,
`cpu`, `ppu`, `extract`, `render`, `audio`. No bare `printf`, no `if (verbose)` two-step.

**A negative result must carry its denominator.** Any check that can report "nothing found" must
also report how much it looked at and what it structurally cannot see. Extractors exit non-zero when
their input is missing rather than emitting empty output. Every instrument gets a `--selftest` that
must produce a positive, and is run against both classes before being trusted.

**The room rasteriser is an instrument, not the game view.** `render_room` (`tools/extract/`) exists
to verify extraction, and its oracle is SameBoy's own picture — `check-extract.sh` compares them
pixel for pixel. Do not weaken that gate to make a run pass; it has already shipped once unable to
fail (instrument I008).

## Build

```sh
CXX=clang++ cmake -S . -B build -G Ninja
CCACHE_DIR=build/ccache cmake --build build
ctest --test-dir build -E tidy && ./build/ffa --selftest   # fast inner loop (<1s)
ctest --test-dir build                                      # full gate (includes clang-tidy ~45s)
```

Requires C++23 (Clang 20+), clang-format, clang-tidy, SDL3 3.4+, CMake 3.24+.
