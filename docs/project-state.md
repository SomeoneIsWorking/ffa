# Project state

Factual capability inventory. Goals are intent (`docs/project-goals.md`), ownership is
`docs/codemap.md`, atomic work is `docs/issues/`.

Baseline: the original Final Fantasy Adventure experience through SameBoy — a 160x144 Game Boy/DX
guest session with source-timed menus, room-local 2D traversal and guest audio. The maintained
LÖVE2D session is the sole product under comparison; the C++/SameBoy path is a development oracle.
Android is inapplicable: no package, Activity/SAF flow, touch layer or performance target.

| ID | Capability | State | Evidence or exact gap |
| --- | --- | --- | --- |
| S001 | Execute the original game through the embedded guest machine | partial | `src/gb/`, SameBoy integration and the C++ oracle apps run the supplied ROM, and `scripts/build-rom.sh` rebuilds the pinned disassembly byte-identically (10,795 symbols); full-game parity is not established — the guest is an oracle, not the product. |
| S002 | Decode and verify the complete ROM world data | partial | Extraction tools, `love/assets/` decoders and the ROM fixtures cover both room encodings; most decoded rooms were never compared against a live guest load, and one visited cell differs from static decoding because a running script rewrites it (issue 0021). |
| S003 | Reconstruct the DX colour presentation | partial | ROM identity path and palette extraction support the supplied colour image through two selector tables; selector `0` and `$7f` are sentinels (block `$1f`, and a live value at `[$d7d4]`), so complete coloured world coverage is unverified. |
| S004 | Run enhanced gameplay in a connected HD-2D world | partial | The C++ renderer streams connected map-space chunks and `love/render/` provides projection, depth-tested FFA sprite geometry, props, terrain and UI; LÖVE world coverage is map `$00` only. |
| S005 | Derive and render faithful world terrain geometry | partial | Authored supports, plateau heights, room seams and collision are validated by the world tests and `love/world/`; other maps and complete climb paths remain open. |
| S006 | Present native actors and live UI state in the diorama | partial | `love/render/` owns projection, sprite, font and UI adapters and the source-timed window/status owners exist; the level-up `$21` fanfare window is missing and status-driven Moogle/Stone pose and Dark palette adapters do not exist (issues 0150, 0151). |
| S007 | Preserve gameplay flow and interaction beyond room rendering | partial | Room setup, story events, input, messages and session seams live in `love/assets/room_story_program.lua` and `love/app/room_session.lua`; room scripts stop at the supported suffix (issue 0144) and no room music is audible (issue 0152). |
| S008 | Synthesize native audio from guest APU programs | partial | Both guest legs survive as built CTest producers (37 SFX requests to 178/178 register events; 30 music requests, 1,042,955 ordered writes); the product has no audio owner at all — no decoder, no synth, no playback (issue 0152). |
| S009 | Verify first-party structure, formatting, lint, build and tests | verified | `scripts/verify.py` runs clang-format, the structure ratchet, bootstrap and LÖVE-project checks, a Clang/Ninja build, CTest, the app selftest and aggregate clang-tidy; hosted CI for Linux/macOS/Windows is not implemented. |
| S010 | Run a native simulation faithful to FFA rules and game feel | partial | NPC death rewards, crystal/Will charge, stat buffs, status effects, the 101-entry XP table, spawn speeds, Moogle and shield direction are owned in `love/game/` with live guest-vs-LÖVE cases exact for four families; the NPC action oracle and damage-recovery differentials cannot run and no canonical new-game state exists (issues 0145, 0146, 0148). |
| S011 | Import and query corresponding authored world geometry and collision | partial | `love/world/` consumes the checked-in `data/diorama` documents and the selftest measures 8 real prop placements with 9,934 voxels; complete map coverage, prop interaction and climb editing remain open. |
| S012 | Present the remake with FFA-derived art and UI | partial | `love/render/` projects source-derived sprites, HUD, font and window atlases with verified tile order and palettes; status-driven pose selection and the Dark palette/world response do not exist (issue 0151). |
| S013 | Use a hand-authored reference colour grade | verified | `src/app/native_reference_palette.cpp` supplies eight four-colour banks, authorial by default and `--colors dmg` as the grayscale comparison; the palette seam test and two renders show distinct outputs. |
| S014 | Resolve the FFA-evidenced first native attack hit | partial | `src/game/native_combat.cpp`/`native_attack.cpp` and `love/game/combat.lua` reproduce the attack and target classes, broad phase, range, first-hit behaviour and the shield block; no steerable state 8, no seven-slot dispatcher, no special timer (issue 0153). |
| S015 | Inspect and hand-tune the authored voxel world | partial | `data/diorama` holds the checked-in terrain, props and scene documents with selftests for seams, source projection, spawn parsing, climb records and a connected walkable census; the intended world is not fully authored and has no in-product editing surface. |
| S016 | Initialize the native session from authored voxels and supplied assets | partial | `love/assets/rom_source.lua` validates the base image by size and SHA-1 from a file or bounded archive and `love/app/rom_setup.lua` persists the selection; the save split has no live differential (0149) and startup New Game/load selection is not reproduced (0112). |
| S017 | Run the source-preserving LÖVE2D native product slice | partial | `run.sh` selects the maintained fork and the fixed-step stories, Lua selftests and windowless engine smoke pass in the gate; packaging, hosted CI and the browser/WASM path are not verified. |

Current focus: S017 — make the LÖVE2D session a usable product path while porting the remaining FFA
rules, actors, progression and world coverage.