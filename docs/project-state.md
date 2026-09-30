# Project state

This is the factual capability inventory. Goals describe intent, issues describe atomic work,
the codemap describes ownership, and the reverse-engineering frontier describes evidence order.

## Comparison baseline

The baseline is the original Final Fantasy Adventure experience executed through SameBoy: a
160×144 Game Boy/DX guest session with source-timed menus, room-local 2D traversal and guest audio.
The maintained LÖVE2D session is the sole product under comparison. Each state item names an
independently observable capability it adds or preserves over that baseline.

## Platform applicability

Linux, macOS and Windows are applicable desktop targets for the LÖVE2D product and its C++ oracle.
Android is currently inapplicable because this repository has no Android package, Activity/SAF
setup flow, touch-control layer or Android performance target.

| ID | Capability | State | Dependencies | Goals |
| --- | --- | --- | --- | --- |
| S001 | Execute the original game through the embedded guest machine | partial | — | — |
| S002 | Decode and verify the complete ROM world data | partial | S001 | — |
| S003 | Reconstruct the DX colour presentation | partial | S001, S002 | — |
| S004 | Run enhanced gameplay in a connected HD-2D world | partial | S001, S002, S003, S005, S006 | — |
| S005 | Derive and render faithful world terrain geometry | partial | S002 | — |
| S006 | Present native actors and live UI state in the diorama | partial | S001, S003, S004 | — |
| S007 | Preserve gameplay flow and interaction beyond room rendering | partial | S001, S002 | — |
| S008 | Synthesize native audio from guest APU programs | partial | S001 | — |
| S009 | Verify first-party structure, formatting, lint, build, tests and instruments | verified | — | — |
| S010 | Run a native simulation faithful to FFA rules and game feel | partial | S001, S002 | G001 |
| S011 | Import and query corresponding authored world geometry and collision | partial | — | G001 |
| S012 | Present the remake with FFA-derived art and UI | partial | S010, S011, S003 | G001 |
| S013 | Use a hand-authored reference colour grade | verified | S012 | G001 |
| S014 | Resolve the FFA-evidenced first native attack hit | partial | S010 | G001 |
| S015 | Inspect and hand-tune the authored voxel world | partial | S010, S011 | G001 |
| S016 | Initialize the native session from authored voxels and supplied assets | partial | S010, S015 | G001 |
| S017 | Run the source-preserving LÖVE2D native product slice | partial | S010, S015 | G001 |

## Current focus

S017 — make the LÖVE2D session a usable product path while porting the remaining FFA rules,
actors, progression and world coverage. Only the maintained LÖVE fork is used for product runs,
windowless tests and offscreen captures. The C++/SameBoy path remains an explicit development
oracle.

## Capability details

Each item names its evidence and then its exact gap. A claim ID in `docs/info/claims/` is a
differentially or disassembly-proven FFA fact; an issue ID in `docs/issues/` is the open work.

### S001 — Execute the original game through the embedded guest machine

Evidence: `src/gb/`, the SameBoy integration and the C++ oracle applications exercise the supplied
ROM; `scripts/build-rom.sh` rebuilds the pinned disassembly byte-identically (10,795 symbols), which
is the address ground truth every other item rests on.

Gap: full-game behavioral parity is not established; the guest exists as an oracle, not as the
product.

### S002 — Decode and verify the complete ROM world data

Evidence: the extraction tools and the bounded ROM asset decoders under `love/assets/` cover the
supported room and presentation formats. `tools/extract/world_census.py --selftest` and the
extraction fixtures cover both room encodings.

Gap: most decoded rooms have not been compared against live guest loads, and one visited cell
differs from static decoding because the running script rewrites it (frontier step `map-extract`).

### S003 — Reconstruct the DX colour presentation

Evidence: the ROM identity path and palette extraction support the supplied colour image; claims
C058/C059 record the two-selector-table mechanism.

Gap: selector `0` and `$7f` are sentinels (block `$1f`, and a run-time value read from live
`[$d7d4]`), so complete coloured world coverage is not verified.

### S004 — Run enhanced gameplay in a connected HD-2D world

Evidence: the C++ renderer streams connected map-space room chunks; `love/render/` provides the
projected scene, depth-tested opaque FFA sprite geometry, props, terrain and UI adapters.

Gap: complete gameplay, dialogue, audio and progression are not wired through the full world; the
LÖVE world coverage is map `$00` only.

### S005 — Derive and render faithful world terrain geometry

Evidence: authored supports, plateau heights, room seams and collision are validated by the world
tests, `tools/validate_native_world_manifest.py --selftest` and `love/world/`.

Gap: other maps and complete climb paths remain open. The topology is demonstrated for connected
outdoor map `$00` only.

### S006 — Present native actors and live UI state in the diorama

Evidence: `love/render/` owns the projection, terrain, sprite, font and UI adapters;
`love/game/window_transition.lua` and `love/game/level_up_window.lua` own source-timed window rows
and the status dialog chain; `love/game/status_infliction.lua` owns the deferred status window.

Gap: the level-up dialog `$21` fanfare window is not implemented and the preview handoff synthesizes
six stale `$12` rows (issue 150); status-driven Moogle/Stone pose selection and the Dark palette
and world adapters do not exist (issue 151); no live level-up lifecycle differential can run.

### S007 — Preserve gameplay flow and interaction beyond room rendering

Evidence: room setup, story events, input, messages and session seams are present in the LÖVE path
(`love/assets/room_story_program.lua`, `love/game/room_story_*.lua`, `love/app/room_session.lua`),
and the real map-$00 corpus retains 21 story roots with 41 recursively discovered call programs.

Gap: room scripts stop at the supported suffix; player-step, Chocobo form, fade, screen-shake,
instant room loads and `$ba` special effects are explicit boundaries (issue 144). No room music is
audible (issue 152).

### S008 — Synthesize native audio from guest APU programs

Evidence: claims C131 and C132 record the source facts and their denominators, and both guest legs
survive as built, CTest-registered producers: 37 SFX requests decoding to 178/178 channel register
events, and 30 music requests whose engine emits 1,042,955 ordered writes across 649,606
lifecycle-traced frames (5 finished, 8 repeated-state loops, 17 active at the 30,000-frame bound; no
request reaches the source halt opcode).

Gap: **the product has no audio owner at all** — no bounded program decoder, no DMG pulse/wave
synthesiser, no playback. `love/game/status_infliction.lua`, `love/game/room_story_events.lua` and
`love/game/script_events.lua` record semantic request IDs (`$06`, `$12`, `$1e`, `$07`, `$1c`, and
`set_music` 0..30) and nothing plays them (issue 152). No register comparators remain.

### S009 — Verify first-party structure, formatting, lint, build, tests and instruments

Evidence: `scripts/verify.py` runs clang-format, the C++ structure ratchet, `tools/project_state.py`,
`tools/check_bootstrap.py`, `tools/check_love_project.py` (Lua selftest plus maintained-fork
windowless engine smoke), every Python instrument `--selftest`, a Clang/Ninja build, CTest, the
application selftest and aggregate clang-tidy. The guest oracles keep their own `--selftest`
coverage, and the three retargeted comparators are registered as CTest selftests.

Gap: hosted CI for the applicable Linux/macOS/Windows targets is not implemented; Android is
explicitly inapplicable. No live guest-vs-LÖVE differential runs in the gate — only its comparator
selftest — because the live legs need the player-supplied ROM and take minutes.

### S010 — Run a native simulation faithful to FFA rules and game feel

Evidence (disassembly-grounded and differentially re-confirmed against the byte-identical guest on
2026-09-30):

| Rule | Claim | Owner | Instrument |
| --- | --- | --- | --- |
| NPC death XP/gold + one chest roll | C118, C122 | `love/game/npc_death_rewards.lua`, `death_chest_conversion.lua` | I038, 4/4 live cases exact |
| Crystal `$32` fills Will to `$40`, subpoint untouched | C119 | `love/game/item_effects.lua`, `will_charge.lua` | I039, 4/4 live cases exact |
| Items `$34-$37` one timed four-stat backup, `$63` cap, `$258 + 10*Will` | C120 | `love/game/stat_buff.lua` | I040, 8/8 live cases exact |
| Mute/Sleep `$03/$04` and `$13/$14`, immunity-filtered, action-gated | C121 | `love/game/npc_status_effects.lua` | I041, 4/4 live cases exact |
| 101-entry XP table at bank08:`$4dd6` and the four growth rows | C117 | `love/assets/progression.lua`, `love/game/level_up.lua` | selftest assertions on the real ROM |
| `spawnNPC` speed from stat row +0 | C113 | `love/game/npc_spawn_state.lua` | selftest poison fixture |
| Moogle blocks the A/B action branch, not movement | C128 | `love/game/attack.lua` | selftest assertions |
| Shield direction uses target-to-interactor | C125 | `love/game/collision_direction.lua`, `combat.lua` | selftest assertions |
| Contact reaction: both timers 1, class `$b0`, `$80`-OR push, speed-scaled move, `$90` target direction, `$40` player bit | C126 | `love/game/player_shield_contact_reaction.lua` (push gates from `npc_motion.lua`) | I042, 8/8 live cases exact |
| Battery save persists four bounded ranges; RNG/NPC/projectile/Will are transient | C116 | `love/game/save_codec.lua`, `session_snapshot.lua` | I040 for the stat-buff save swap |

Gap: the NPC action oracle (C110-C112) and the NPC damage-recovery differential cannot run — the
actor does not own the guest's runtime direction byte, the object direction byte, or the per-tick
behavior-delay gate, and a defeated NPC does not clear its action bytes (issues 0145, 0146). There
is no canonical new-game state owner (0148), no attack-object
function state, seven-slot table or special timer (0153), and no Moogle defense zero (0151). The
shield-contact reaction is owned and differentially verified, but no session calls it yet:
`love/game/attack_runtime.lua` still returns immediately on a shielded hit.

### S011 — Import and query corresponding authored world geometry and collision

Evidence: `love/world/terrain.lua`, `support_geometry.lua`, `props.lua` and `prop_collision.lua`
consume the checked-in `data/diorama` documents; the selftest suite measures 8 real prop placements
with 9,934 voxels and asserts blocked/unblocked steps, and the topology census covers the authored
map-$00 region.

Gap: complete map coverage, prop interaction, vertical clearance and climb/topology editing remain
open.

### S012 — Present the remake with FFA-derived art and UI

Evidence: `love/render/` projects source-derived sprites, HUD, font and window atlases; the atlas
and font decoders preserve source tile order and palette indices and are verified at target size.

Gap: status-driven pose selection (Moogle/Stone) and the Dark palette/world response do not exist
(issue 151); the full user-facing presentation is incomplete.

### S013 — Use a hand-authored reference colour grade

Evidence: `src/app/native_reference_palette.cpp` supplies eight four-colour banks for the native
world and player presentation, with the authorial grade as the default and `--colors dmg` as the
explicit grayscale comparison; both run base-ROM-only. The palette seam test and two Vulkan renders
show distinct authorial and DMG outputs.

### S014 — Resolve the FFA-evidenced first native attack hit

Evidence: `src/game/native_combat.cpp`/`native_attack.cpp` and their tests reproduce the attack and
target classes, the strict 16-source-pixel broad phase, inclusive range, self-skip, object-ID order
7-19, first-hit behaviour and the launch/continuation transitions. `love/game/combat.lua` adds the
corrected `npcTestShield` direction, the stat-row bit `$40` and the pre-RNG block; `love/selftest.lua`
asserts frontal, reversed, same-position, diagonal and no-shield outcomes plus a shield-blocked
projectile that consumes no RNG.

Gap: the attack owner implements only the normal record-advance path — no steerable state 8, no
state-3 wrap loop, no seven-slot dispatcher, no special timer — and there is no live guest
differential for NPC shields or attack tile verdicts (issues 0153, 0151). The shield-contact reaction
owner exists (C126) but the attack runtime still returns before calling it.

### S015 — Inspect and hand-tune the authored voxel world

Evidence: `data/diorama` contains the checked-in terrain, props and scene documents consumed by
`love/world/`; the topology selftest covers the authored map-$00 region, support seams, source
projection, spawn parsing, parsed climb records and a connected walkable census.

Gap: the intended world is not fully authored or qualified, and climb/topology authoring has no
in-product surface.

### S016 — Initialize the native session from authored voxels and supplied assets

Evidence: `love/assets/rom_source.lua` validates the supplied base image by size and SHA-1 and
accepts a direct file or a bounded archive containing exactly one match;
`love/app/rom_setup.lua` presents a missing-ROM path and persists the selection transactionally;
`love/game/room_npc_lifecycle.lua` activates and clears the room-local roster from source columns;
`love/game/room_setup_runtime.lua` and the spawn transaction owners reproduce `checkNpcPotentialPlacement`,
the count/location rolls and the two `spawnNPC` reads as one shared-RNG sequence.

Gap: the LÖVE durable/transient save split has no live guest differential (issue 0149); the menu has
no save/load command path (issue 110); startup New Game/load selection is not reproduced (issue 112).

### S017 — Run the source-preserving LÖVE2D native product slice

Evidence: `run.sh` selects the maintained fork; the fixed-step room stories, source-timed visual
effects, Lua selftests and the windowless engine smoke pass through `tools/check_love_project.py`,
which is part of the full gate.

Gap: the complete user-facing remake, the packaging matrix, hosted CI and the required browser/WASM
path are not verified.

## Retired host: what was kept

The Godot tree was deleted from the working tree. What survives is FFA knowledge, not the retired
implementation: 22 restored claims (C110-C133, of which C114 and C133 were Godot-only and are gone),
4 restored instruments (I038-I041, all re-run against the LÖVE host on 2026-09-30), 29 retained
issues rewritten to name LÖVE owners, 24 issues dropped because LÖVE demonstrably has the behavior,
the ordered RE frontier in `docs/re-frontier.md` (37 steps with status/evidence/where/gap restored),
and 9 new issues (0145-0153) naming each missing LÖVE port and the oracle to rebuild.

Every retained C++ guest producer stays built and `--selftest`-registered, so the guest half of every
deleted differential is still reproducible even where the LÖVE half is missing.

## Release gaps

The project is not release-complete. Remaining gates include complete LÖVE gameplay coverage,
cross-platform packaging and CI, full world traversal, a native audio owner, user-data setup, and the
required browser/WASM path for a maintained migrated project.
