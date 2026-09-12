# ffa — Final Fantasy Adventure LÖVE2D remake

A native LÖVE2D game inspired by *Final Fantasy Adventure* (Game Boy, 1991): FFA mechanics are
being ported from the disassembly, while the new world remains hand-authored from uniform
1/16-cell terrain and staged with Adventures of Mana's 3D proportions. The existing Godot scene
is retained as a verified migration reference; it is not a second shipping target.

**This project ships no game content.** No ROM, no patch, no extracted graphics, audio or text is
stored in this repository. You supply your own legally obtained files; everything else is generated
on your machine and kept in a private cache.

## Requirements

- LÖVE 11.5 or newer
- LuaJIT or Lua 5.1-compatible tooling for the migration selftest
- `uv`
- Your own copy of **Final Fantasy Adventure (USA)** — 256 KiB, sha1 `8b93c55e…`
- Optional C++/SDL development dependencies for the legacy oracle (`clang++`, CMake, Ninja, SDL3)

## Getting started

```sh
git clone --recurse-submodules <this repo>
./run.sh                  # launches the native LÖVE2D migration target
```

`run.sh` is a zero-argument slim shim into the locked `uv` environment and always launches the
intended LÖVE2D product. `bootstrap.py` discovers LÖVE from
`LOVE_BIN` or `PATH`, validates a configured base ROM, and refuses with platform-specific install
commands when LÖVE is missing. The LÖVE app validates and transactionally stores an accepted ROM in
private LÖVE user storage, then loads only its decoded presentation data into the session.

On first launch, the maintained LÖVE fork's native Browse action accepts one base ROM or ZIP; stock
LÖVE also accepts drag/drop or a typed path. ZIPs may contain one nested ZIP and must contain exactly
one SHA-1-matching 256 KiB image; archive paths, entry counts, compressed bytes, expanded bytes,
and duplicate matches are bounded before replacing the private install. An `.env` entry, `--rom`,
or repo-local drop-in remains available for automated and developer setups. Once a ROM is loaded,
press `M` to open the LÖVE item/magic/equipment menu; use arrows and `Z` to select the active loadout,
then navigate to its system page for two-step save/load commands. The checkpoint includes level/XP/money,
script flags, resources, and inventory/loadout state in one of two private slots. NPC death rewards
now create source-selected chests that open on contact, apply their decoded reward scripts, show
source-timed messages, and become empty chests. Supported self-target/item-status effects,
offensive item/spell attack timelines, and level-up stat/resource transitions are ported;
audio, room-story triggers, and complete source parity remain open.

The current LÖVE2D slice shows setup until a validated ROM is installed, then opens on the authored
terrain view. Arrow keys move the ported player at one 1/16-cell per fixed FFA logic tick. When
`FFA_ROM`, `.env`, `--rom`, a file drop, or a supported repo-local drop-in supplies the image, its
normal player pose is rendered and the current authored room spawns decoded NPC poses. Crossing a
room boundary replaces its NPCs and chests; loading a checkpoint rebuilds the saved room's runtime
actors instead of serializing them. Movement follows map-wide raised support contours across room
seams, including the eastern exit from the authored spawn. The current view renders authored floors,
1/16-lattice raised caps, cliff sides, and exposed authored voxel prop faces in one depth-tested 3D
scene mesh. Opaque decoded player, NPC, and projectile pixels also use that world-space depth pass;
source animation coverage and final terrain art remain unfinished. Source
actors render their selected poses; attack-record
collision, physical damage/recovery, the direct NPC behavior/action family, and the bounded source
`$02` enemy projectile families are
wired; authored voxel props now block player/NPC/projectile steps and the source `$20-$7f`,
`$90-$9f`, `$b0-$bf`, and `$c4-$df` NPC action families are dispatched through their source
profiles/preflight, while organic high-action presentation/timing, object-to-object/source-tile
collision, and other weapon execution remain open.

Developer-only interactive probing uses the public
[maintained LÖVE fork](https://github.com/SomeoneIsWorking/love) at revision
`36906892207bf4a877f3a59032ca82ea1fa72e36` (based on upstream LÖVE 12.0), with its optional
Lucent-backed module;
invoke the named bootstrap tool directly with its explicit options, such as
`uv run --frozen python bootstrap.py -- --probe --probe-port 32123`, then `POST /command` with form fields such as
`action=right&state=pressed`, and `GET /state`. The normal installed LÖVE binary does not expose
this module and remains the default launcher target.
For update-only tests without a display server, set `LOVE_BIN` to the built fork and add
`--headless --probe` after the bootstrap separator. This disables rendering and audio, but keeps
the fixed-step game and HTTP probe running; it cannot produce screenshots.

The legacy C++/SameBoy executable remains a development oracle, but is not the native product:

```sh
./build/ffa --headless --replay <log> --dump-state
./build/ffa --headless --gameplay enhanced --replay <log> --dump-state
```

Those explicit oracle commands are the only place this repository runs the original ROM. They are
for porting checks and reference captures, not the game launched by `./run.sh`.

Instead of the first-launch picker or `.env`, you may simply drop `rom.gb` (and `ffa-dx.ips`) into
the project directory. Content is identified by SHA-1; anything else is rejected rather than decoded
with addresses that would silently be wrong for it.

The legacy native renderer and Godot reference use the base FFA ROM and checked-in authoring:

```sh
./build/ffa-native-world --play
./build/ffa-native-world --out scratch/screenshots/native.png
```

It does not read an AoM archive or generated AoM cache. The reference migration currently covers FFA
directional movement, a hand-authored forty-room voxel region with connected west/north/east/south
extensions, volumetric authored landmarks with solid authored occupancy, FFA player/Rabite/Goblin art, source-selected NPC
behavior rows, sword combat timing with same-frame blocked-launch completion, directional enemy shields,
per-NPC hit recovery with deferred damage and repeated placement-based hits, the Rabite's decoded cardinal projectile, and
initial FFA-shaped item/spell/equipment state plus the adapted C-key Cure/status/Crystal/timed-stat-buff item paths,
M-key item/magic/equipment selection menu, adapted V-key spell paths including Ice's eight-direction
projectile steering with collision-checked launch placement, stationary full-Will sword loops
with held-A release/expiry, and bounded FFA
flag/reward script effects, pre-game New Game/load selection, and a confirmed two-slot system-menu
save/load flow. XP rewards now use the supplied ROM's 101-entry threshold table and open a paused,
confirmed Power/Wisdom/Stamina/Will growth choice that recomputes and fills HP/MP. Reward-class
enemy deaths apply the decoded XP and gold with FFA's independent random bonuses and preserve the
following chest roll; successful rolls use FFA's three-type chest conversion, decoded source scripts,
clear-delimited message pages, and room-actor replacement. Crystal item `$32`
fills the native Will gauge to FFA's `$40` maximum without resetting its accumulation subpoint. Nectar,
Stamina, Wisdom, and Will items apply their decoded `+15` stat for FFA's Will-scaled duration, refuse
overlap through one shared backup, and restore the original four stats on expiry or level-up. Other item
effects, full actor/projectile behavior, and the rest of the world are still being migrated.

Successful contact/projectile hits also use FFA's evidenced status roll; the native session tracks
the five known status lifetimes and Poison/Fuji periodic effects. Status, chest-message, and level-up
windows use FFA's setup-plus-row open/close timing and restore covered rows from the top. Level-up
opens the live-world recovery message for the source `$96` ticks, then presents the ordered
fullscreen status, explanation, growth-choice, confirmation, and post-growth status-dismissal
route, printing each configured menu content item on its own fixed tick. Its level-up music
transition is source-backed and exercised by the production session; the live guest lifecycle
differential remains under migration alongside broader story progression.
The native session stores two versioned `user://` slots for its adapted
progression/inventory/player snapshot. They can be loaded from the startup screen and saved or
loaded from the in-game system page. Matching FFA's save contract, a load rebuilds authored NPCs
and clears projectiles instead of serializing room-local runtime; room-triggered story content is
not ported yet.

## How it works

The native game does not run the original game logic. FFA's disassembly is the development
reference for porting mechanics and behaviors into native owners; the supplied ROM is read only
during initialization for presentation and bounded data tables. The new world is authored rather
than inferred from AoM geometry at runtime. The LÖVE2D migration has a native 3D terrain pass,
but the final 3D scene still needs integrated actors, props, materials, and occlusion.

The legacy [SameBoy](https://github.com/LIJI32/SameBoy) core (vendored unmodified) is an interpreter
that runs the real ROM only in the explicit C++ oracle executable. That path exists for byte-exact
behavioral comparison, reference captures, and decompilation evidence; it is not part of the native
session. FFA has no offline guest-code translator, generated guest corpus, or static guest execution
product.

The C++ oracle's native presentation and hook tables are development instruments. The shipping
direction is the LÖVE2D native session: ported state transitions, adapted input, hand-authored
terrain, and eventually FFA-derived assets.

Addresses and symbols come from the [FFA-Disassembly](https://github.com/daid/FFA-Disassembly)
project, vendored as a submodule. `scripts/build-rom.sh` reassembles it and proves the result is
byte-identical to the ROM you are running — if that gate fails, nothing built on top of it is
trusted.

## Layout

| Path | Role |
| --- | --- |
| `run.sh`, `bootstrap.py`, `pyproject.toml`, `uv.lock` | locked native LÖVE2D launcher and setup policy |
| `main.lua`, `conf.lua`, `love/` | LÖVE2D lifecycle, movement, authored terrain/props/actors, ROM player/NPC assets, 3D terrain mesh, and projected overlays |
| `godot/` | native game, editor authoring, ported gameplay state, voxel presentation, and FFA asset decoders |
| `src/core/` | ROM provisioning, config, logging |
| `src/gb/` | the guest machine (SameBoy Core) and the ROM symbol table |
| `src/hooks/` | symbol-keyed native override registry |
| `src/game/` | native view of live game state, read from WRAM by symbol |
| `src/world/` | extracted maps, metatiles, heights, materials |
| `data/diorama/` | hand-authored terrain, voxel models, prop placements, and native setup |
| `packaging/` | redistributable desktop identity assets; never game content |
| `src/render/` | SDL3 GPU diorama renderer |
| `src/app/` | SDL window, RmlUi control panel, input and asset orchestration |
| `tools/` | ROM extraction, symbol generation, metatile authoring |
| `third_party/FFA-Disassembly/` | submodule — the address/symbol ground truth |
| `third_party/SameBoy/` | submodule — the guest core (MIT, unmodified) |
| `docs/` | codemap, claims/instruments registry, issue catalog, RE frontier |

## Reverse engineering

Ghidra ships no SM83 (Game Boy) processor — only Z80, which is a different CPU and would decode
silently wrong. Install the language once, then decompile bank-0 routines to C with the
disassembly's symbol names already applied:

```sh
./scripts/ghidra-setup-sm83.sh          # installs GhidraBoy's SLEIGH language
./scripts/ghidra-decomp.sh 255d 2546    # -> scratch/decomp/<addr>_<name>.c
```

## Diagnostics

Everything goes through one channel-gated logger. No ad-hoc prints.

```sh
FFA_LUCENT_DEBUG=boot,cpu,render ./build/ffa      # or 'all'
FFA_LUCENT_LOG_FILE=scratch/logs/ffa.log ./build/ffa
```

## Verification

```sh
./scripts/build-rom.sh     # foundation gate: disassembly rebuilds your exact ROM
./scripts/check-state.sh   # replays a recorded session; state view must match the running game
./scripts/check-extract.sh # ROM-decoded maps/tiles must match the running game
./scripts/verify.py        # format, structure, Clang build, tests, selftest and clang-tidy

# boot the real game headless and dump what it drew
./build/ffa --headless --frames 600 --screenshot scratch/screenshots/title.png

# read live world state out of the running game
./build/ffa --headless --frames 600 --dump-state

# bring your own save; .sav files are interchangeable with other emulators
./build/ffa --load-sav mysave.sav
```

## Licence

The code in this repository is MIT, as are both vendored submodules
([SameBoy](https://github.com/LIJI32/SameBoy), Expat licence) and the boot ROM built from SameBoy's
sources. It contains no Square Enix material. *Final Fantasy Adventure*
and *Seiken Densetsu* are trademarks of their respective owners; this project is unaffiliated.
