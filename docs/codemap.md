# Codemap

The single-page answer to **what is where, what's done, what's missing.**
Update the relevant row in the SAME commit that changes a subsystem.

Legend: ✅ done (verified on real data) · 🟡 partial (documented gap) · 🔬 built/parsed but not wired · ⬜ missing.

## What this project is

SameBoy's core runs the player's real ROM, so game logic is byte-exact. The renderer does not read
Game Boy video memory — it reads *semantic* state (room, metatiles, the 20 entity slots) from known
WRAM addresses and draws a 3D HD-2D diorama from data extracted out of the ROM. A symbol-keyed hook
table lets native C++ run beside a ROM routine and be compared against it (`verify`), which is how
reimplementations are proven; running one INSTEAD of the ROM (`on`) is for overrides meant to change
behaviour, not for faithfulness — claim C023 measured why. The migration unit, if the port ever
takes over the simulation, is the whole logic TICK, not the routine (frontier step `reimpl-tick`).

The guest core is SameBoy (submodule, MIT, **unmodified**). It is not a placeholder: at Game Boy
scale a hand-written core buys no performance, only weeks of divergence-chasing, and SameBoy happens
to expose exactly the three hooks this design needs — `GB_get_direct_access` (state view),
`GB_set_execution_callback` (native overrides) and rgbds `.sym` loading.

How the code is wired — the data flow, the coordinate and atlas conventions, the fixtures and the
traps — is [`orientation.md`](orientation.md). Ordered RE progress lives in
[`re-frontier.md`](re-frontier.md); proven facts and tool trustworthiness in [`info/`](info/); past
bugs and dead ends in [`issues/`](issues/).

## Subsystems

| Subsystem | Status | Where | Gap / next |
|---|---|---|---|
| ROM provisioning | ✅ | `src/core/rom_source.cpp` | Finds base ROM + optional DX patch via `--rom`/env/dotenv/drop-in, verifies SHA-1, applies the IPS in memory. Every failure enumerates all locations searched. |
| SHA-1 / IPS | ✅ | `src/core/sha1.cpp`, `src/core/ips.cpp` | Tested against published vectors and inputs that MUST be rejected. **Expansion pads `$00`** — `$ff` silently corrupts a growing patch. |
| PNG writer | ✅ | `src/core/png.cpp` | Dependency-free (stored deflate). For screenshots and extraction dumps. |
| Disassembly gate | ✅ | `scripts/build-rom.sh` | Reassembles the submodule and proves byte-equality with the player's ROM; emits `rom.sym` (10,795 symbols). Validated in both directions. |
| Symbol table | ✅ | `src/gb/symbols.cpp` | Parses rgbds `rom.sym`: 10,795 symbols, 475 in WRAM. Refuses a missing/empty/unparsable file rather than returning an empty table. |
| Guest machine | ✅ | `src/gb/machine.cpp` | SameBoy Core wrapped behind run_frame / memory views / execute hook. Boots FFA to a pixel-correct title screen. Boot ROM is SameBoy's own MIT one, assembled from source at build time and embedded. |
| Reference picture | ✅ | `src/gb/machine.cpp` | SameBoy's own output as RGBA8888 — the instrument for verifying extracted data and the state view, and the eventual "classic mode". |
| Authoring inspector | ✅ | `tools/extract/tile_look.py` | Shows the metatiles that still need a `raise=` decision, biggest first, as 16x16 text pictures — because `world_census.py` says WHICH are unauthored and can never say what they depict. Each tile is drawn in the palette of the room that holds it MOST OFTEN, with that map's ground colour marked wherever it lands among the four indices: an index drawn in the ground colour is floor showing through and must stay flat, and it is **not always index 0** (caves `$4f` is index 1). Critically it checks every room holding the tile and REFUSES to suggest when they disagree — caves `$30`/`$25`/`$35`/`$14`/`$03` each give two different answers across 14-27 rooms, because a DX palette belongs to the room. Prints a suggested line, labelled with its own 37% agreement against hand-authored masks (issue #49) so it cannot be pasted unread. `--brief` for one line per tile. |
| World census (static) | ✅ | `tools/extract/world_census.py` | **The whole world from the ROM alone — no emulator, no save state, no harvest, no explorer.** Sweeps all 16 map headers and every room in every room table: **1100 rooms, 1100 decoded, 0 failed, 88000 cells** (claim C053, instrument I017). Checked for inflation rather than assumed: 0 all-`$00` rooms, 0 null tile pointers, 31 of 1100 uniform. Cross-references `data/diorama/shapes.txt` and ranks the unauthored metatiles by **how many cells of the world they cover**, which is the authoring worklist in impact order rather than encounter order. This is the answer to a question every other coverage tool got backwards: they measure where someone WALKED, and the harvest corpus they all rest on is **62 of 1100 rooms, 5.6% of the world**. Variety is not uniform — RLE maps differ ~67-75 of 80 cells room to room, the 11 templated maps only 8-21, so authoring one templated map's metatile lands on all 64 of its rooms. Refuses with exit 2 on a missing/unknown ROM and prints what it could not decode rather than dropping it. **It reports coverage, never correctness**: unauthored cells already lie flat by default, so a cell moving to authored can change zero pixels — proved deliberately, `* $00 flat` took map `$0b` (2,2) from 22/80 to 70/80 authored with a byte-identical PNG. |
| World coverage (walked) | ✅ | `tools/coverage.py`, `src/probe/room_harvest.cpp` | Reads every room anyone has walked into (`scratch/harvest/`) back against the ROM decode and reports, with denominators: how many agree (**58 of 62 rooms exactly**, and **9 of 10 rooms walked on both images loaded identical indices**), whether the DX image lays rooms out the same as the base ROM (**claim C024** — yes, with ONE counterexample: map `$07`, whose room data the patch relocates to bank `$18`, issue #47), per-map coverage (rooms walked, on DX, with palette indices, with COLOURS), how much of each map's metatile set is authored, and **where to walk next**. `--check` exits non-zero on a mismatch. Refuses loudly when the harvest directory or the ROM is missing rather than reporting an empty world as clean. It had been CRASHING on rows shaped `tiles | colours` (no palette column) and so could not verify C024 at all; the parser now tells the two row shapes apart by token shape rather than position. The broader grid oracle is `tools/extract/check_harvest_grids.py` (instrument I014): the ROM decoder against the 80 indices the GAME loaded, **15677/15680 cells over 196 room-visits, 52 rooms, 10 maps**, scoring against the DX image too and reporting which one a row matched. |
| Data extraction | 🟡 | `tools/extract/ffa_rom.py` | Map headers, metatile tables, RLE room grids and background tilesets decode and are verified against the running game. All 1100 rooms decode, both encodings. **Every room harvested from the running game matches exactly — 15/15 rooms, 1200/1200 cells.** 1085 rooms decoded but unvisited. Character sprites come from live OAM+VRAM (`compose_sprites.py`), not static extraction — see the design note. Text/scripts not started. |
| DX palettes | ✅ | `src/gb/machine.cpp`, `--dx --dump-palettes` | The DX image renders correctly in full colour and its 61/64 CGB palette entries are dumpable per scene. Needed the IPS expansion-padding fix (`$00`, not `$ff`). |
| Game state view | ✅ | `src/game/state.cpp`, `src/probe/session_checks.cpp` | Binds 21 symbols; room grid, coords, doors, player stats and the entity table verified against real gameplay by `scripts/check-state.sh`. **Player is object slot 4** (ROM: `createPlayerObject` `ld C,$04`, collision `$c9`). Entity table corroborated across 7 objects incl. 5 enemies. Unverified: struct bytes `0b-15`, and metasprite pointers are read but not yet resolved to graphics. |
| Persistence | ✅ | `src/gb/machine.cpp` | Battery `.sav` (portable, 512 B for MBC2) and SameBoy save states. Round-trip verified; both refuse missing files loudly. |
| Interactive shell | ✅ | `src/app/window.cpp`, `src/app/scene_assets.cpp`, `run.sh` | SDL3 window at integer scale, keyboard + gamepad, F5/F9 state, F2 screenshot. Draws the reference picture, and **TAB switches to the live 3D diorama** (`set_alt_view`). `scene_assets.cpp` finds and loads everything the diorama needs — ROM tables, shape table, art, models — once, instead of the two verbatim copies main.cpp used to carry. |
| Input recording | ✅ | `src/app/input_log.cpp` | Change-only text log; replay is deterministic (verified: identical screenshot hashes across runs). Rejects empty/unparsable/out-of-order logs. |
| Metatile collision | ✅ | `src/world/collision.cpp`, `tools/collision_classes.py` | The rule is transcribed branch by branch from `checkTileCollision` (bank00:`$190f`) — the **half-tile second stage** (`$1a0b`) and the **door path** (`$1991-$1a0a`) included — and the pixel→tile conversion is read from `$0678` rather than fitted. **Verified against the running game on its own calls**: a 200k-frame autonomous session gives 1163 player calls to `checkTileCollision`, **1163 agreed, 0 disagreed, 0 unanswerable**, reaching 282 open / 425 half-tile / 456 door. Both branches that once had zero real-play evidence now have hundreds. **Every branch is transcribed**, both encodings and the `$199c` path: 266 fixture calls and 1163 on a 200k session, all agreeing, **0 unanswerable**. Encoding-0 leaves the caller's direction bits in `C`; encoding-1 replaces `C` with a door-slot mask (**claim C031**). What is NOT evidenced: every verified call is movement mode 1 (land) — modes 0, 2, 4, 6, 7 are unnamed and the water branch has no real-play calls. `collision_classes.py` reports all 8 branches reached over 1864 metatiles and names the **360 of 1068 rooms that place half-tile terrain**. |
| World data (C++) | ✅ | `src/world/rom_data.cpp` | Map headers + metatile attributes for the renderer; mirrors the verified Python pipeline. Refuses a ROM that is not the supported image. |
| Metatile heights | ⬜ | _planned: tools/tileauthor/_ | ~600 entries auto-derived then hand-authored. Colour is solved; height/material is not started. |
| HD-2D renderer | 🟡 | `src/render/diorama.cpp`, `src/world/diorama_mesh.cpp`, `src/world/metatile_shapes.cpp` | SDL_GPU/Vulkan, perspective camera, rendered offscreen and read back so frames are checkable headlessly (`--diorama <png>`). **Voxels are the technique**: each PIXEL of the game's own tile becomes a column and every face samples that same pixel, so no vertical face is ever invented — which is the constraint the whole design turns on (a top-down metatile contains no picture of an object's side; extrusion with stretched art was tried twice and is a recorded dead end). Placement is **hand-authored** in `data/diorama/shapes.txt`, hot-reloaded; `group=` merges adjacent cells into one object. Hand-woven `.vox` **models** cover what a top-down tile cannot state (a stool's legs, a pot's belly), and `paint=tile` colours them from the game's own pixels so a model is the object CONVERTED, not redrawn. **Thirteen models**, plans in `data/diorama/voxels/src/*.vxt`: bed, pot, stool, conifer, bush; the outdoor set cliff / broadleaf / boulder / barrels / thicket; `crystal` for the caves' rock spires; `stoneblock` and `cone` for the interiors; `cliff_nw`/`cliff_se`/`cliff_sw`, the diagonal cliff corners, masked out of `cliff.vxt` so their crowns join it without a seam; and `vessel`, a 16x32 two-cell urn placed with `group=urn` over `$0c`+`$1c`. A model tops out at 15 voxels — one cell — because a voxel is 1/16 of a cell and a height grid's characters stop at `f`, so nothing taller than a cell can be woven as one piece. The outdoor five exist because `raise=` is a claim that a tile's colour indices split into object and floor, which is FALSE for a shaded solid — the light index is the lit top of each crag, so dropping it left cliffs and trees as combs of separate pillars (issue #50). Authoring from the picture rather than from a guessed name also caught four tiles named wrong: `$5b` is water and was standing 151 cells up out of the lake, `$7c` is grass, `$4f` is barrels, `$64` is a cliff. Terrain art, palettes, VRAM bank and flips come from the **live BG tilemap**, not ROM tile numbers (claim C020, issue #32). Characters are camera-facing billboards from live OAM+VRAM. Three cameras in `src/render/camera_rig.cpp` (room / follow / first). **100% of the PLAYABLE world's 85440 cells have a placement** — all fifteen walkable maps at 100.0%, the only remainder being the title map $07, which is not a place the player stands (claim C055). 88000 cells including it, 98.5%. (`world_census.py`), up from ~47%: the 16 maps share only FIVE metatile tables, named by the disassembly itself — outdoor, indoor, title, caves, town (claims C054/C055), so a `02,04,05,06 $28 ...` multi-map key gives every map in a tileset the same decision — the missing middle between a per-map line and a `*` wildcard that reaches into tilesets where the index means something else. That wildcard over-reach was issue #48: the interior-wall `*` block stood 4049 cells of outdoor ground and water up 1.15 units, inside a coverage number that called them authored. **13601 cells remain SOLID and need a genuine shape judgement** — the ROM's land/water bits settle the rest without one. Nothing draws mid room-transition (SCX/SCY nonzero) — it says so rather than guessing. `face=camera` uprights are baked +z and will show edge-on in a rotated view. **`--rom-room MAP:X,Y` draws a room the machine has never been in**, in DX colour, from the ROM alone — `RomData::room_grid`/`tile_pixels` decode the grid and the tiles, and claims C036-C038 supply the colour. Cross-checked against the live path on a visitable room: identical 154344-vertex mesh, differing only by the sprite quads the ROM path structurally cannot have. DX colour is lifted out of the live tilemap and into the ROM: `tools/extract/dx_attrs.py` reimplements the patch's per-cell palette (claims C034-C036) and predicts 320/320 room cells on three scenes across two maps; only the $DA00 tile table is still read live. A **device-loss latch** (`Diorama::device_lost()`) is process-wide and one-way: the first failed acquire, failed submit or fence wait past `kFenceTimeoutMs` switches the renderer off and ends the run, because the damage from a GPU fault is the submits AFTER it, into a card the kernel is resetting. Detail lives in `docs/re-frontier.md` step `hd2d-render`; this row deliberately does not repeat it. |
| Autonomous play | ✅ | `src/probe/explorer.cpp` (`--explore`) | Drives the player from the WORLD rather than a frame counter: **breadth-first search** over the room's 20x16 grid of 8-pixel tiles, asking the game's own question via `can_step()` — `$0678`, the direction-specific call-site adjustment, and `$18c0`'s `inc D`. Observation overrides the rule: a heading that fails to move the player is remembered as blocked for that spot. Presses buttons only, so a run is a real play session and its harvest is real coverage. **ffa.state 4 rooms / 2476 steps, dx.state 2 rooms / 2215 steps** over 20k frames (was 3/171 and 3/1723 — dx trades a room for 13x the movement). The old freeze was two explorer bugs, not the game — a negative-coordinate guard that stopped the planner running at x=0, and a shadowed name that made every planned route one step long (issue #37). **The door path is deliberately NOT used for planning**: it is verified 456/456 yet costs 2476 steps → 155, because accuracy against the game's own calls does not predict planning value (claim C030, issue #38). Reports an edge audit, a real-exit score, a plan-fate breakdown and a **route-shape** line every run so the next attempt starts from numbers. **The route shape is the one that mattered**: `dx.state`'s "6 rooms, 101 changes" is 79% one ping-pong pair plus 10 warps (instrument I011), so the room count was never measuring a tour, and the six A/B variants scored against it — including the metatile-node planner, which moved the direction mix hard and coverage not at all — were scored on the wrong number. The planner is exonerated: the route is a script WARP into a two-room pocket, and warps are script operand bytes (claim C041), so no search heuristic reaches further — issue #41 is not a planning problem. `--exercise-parity` makes it step onto half-tile terrain on purpose, which is how the collision rule's second stage got its first real-play evidence (claim C045). |
| Reimpl. checks | ✅ | `src/probe/collision_check.cpp`, `src/probe/trace_points.cpp`, `scripts/check-collision.sh` | Asks whether a reimplemented ROM rule agrees with what the game **actually did**. The authoritative check is an **exact oracle**: an execution hook at `checkTileCollision` reads the guest's own A/HL/D/E/C, and hooks at **all EIGHT verdict sites** read the Z flag the game itself branched on — four in bank 00's movement dispatch (`$0720/$0755/$078d/$07c4`), two NPC sites in bank 03 (`$44a0`/`$550f`, bank-qualified), and two in `checkProjectileTileCollisions` (`$18f3`/`$1905`). Watching only the first four left 152 calls a run seen and never verified. So there is no position delta, no reconstructed coordinate and no frame selection to be wrong about. **279 calls on the fixtures, 0 disagreements.** It reports a PER-MODE census over every object (not just the player) and prints seen-vs-verified separately, so a mode that is called but whose answer is never observed cannot read as "not reached". Modes 0/1/2/3 are verified against real play; the half-tile SECOND STAGE finally has evidence too — 153 calls split 76 via `$1a28` and 77 via `$1a20` — reached by `--exercise-parity`, because the planner's refusal to step on half-tile cells was a self-fulfilling blind spot (claim C045). A widening of the oracle past the player first invented 98 disagreements and two verified modes, all mispairings; it now requires `wObjectIDCopy` to match at call and verdict and reports dropped captures as pairing failures rather than evidence (issue #46). It also scores the **explorer's heuristic** on those same calls (30 agreed / 16 disagreed) so the two rules are compared on identical evidence. The older delta-driven counters remain as advisory only and decide nothing — they were wrong in both directions (instrument I006). `src/probe/trace_points.cpp` (`--trace`/`--watch`, instruments I007/I015/I016) is the read-only guest trace that caught it, and is trusted. Both now print the MAPPED ROM BANK, and `--watch` also prints the map and room: a register pointing into `$4000-$7fff` names a different byte in every bank, and omitting that cost issue #47 six wrong hypotheses before the answer turned out to be bank `$18`. |
| Native overrides | 🟡 | `src/hooks/overrides.cpp`, `scripts/check-overrides.sh` | Symbol-keyed, three modes per routine: **off** (the ROM runs), **verify** (both run, compared at the return — registers AND flags — with counts and the first disagreement printed), **on** (the native body runs and the instruction fetch at the entry point is answered with `$c9`, so a synthesised `ret` returns to the caller; the ROM body is untouched and runs again the moment the stub is removed). One routine so far: `MultiplyHL_by_A`, **354/354 calls identical to the ROM** across both fixture sessions (`scripts/check-overrides.sh`, which FAILS on zero calls compared as well as on any disagreement). **`verify` is not transparency**: with `=on` the world diverges anyway, because a native body plus a `ret` costs 16 cycles where the routine cost hundreds and FFA reads `rLY` as a deadline (claim C023, issue #35). So `on` is for overrides that are MEANT to change behaviour; nothing is cycle-faithful yet. **What `verify` actually compares is four register pairs** — AF/BC/DE/HL, no memory, no frame — so a memory-touching override must not be added until the comparison covers what it writes. The leak set is now bounded: **claim C026** enumerates it. |
| Audio | ⬜ | _planned: src/audio/_ | APU synthesis from the ROM's channel programs. |

## Design: what is static and what is live

World geometry (maps, metatiles, tilesets) is extracted from the ROM and drives the 3D diorama.
**Character sprites are read from live OAM+VRAM instead** — metasprite tile numbers are VRAM slots
the game allocates at runtime, so resolving them statically would mean reproducing its upload logic.
OAM already holds the answer the game computed.

## Ground truth (established, do not re-derive)

- Base ROM: `SEIKEN DENSETSU`, 256 KiB, 16 banks, **MBC2+battery**, DMG-only.
  sha1 `8b93c55ee2660c60cf86dd70058f96ace98782c8`.
- DX IPS: 1451 records → 1 MiB, 64 banks, MBC5, CGB-only (`0xC0`). Patched sha1 `1ef57a4e…` (was recorded as `f47e6ca7…` until the `$ff`-padding bug in issue #22; that value is retracted).
- World: 16 maps → grids of rooms (map 00 is 16×16). Per room: a script/object table pointer and an
  RLE metatile stream. `third_party/FFA-Disassembly/src/data/map/` (11-byte headers, `*_rooms.asm`).
- Metatiles: 6 bytes — four 8×8 tile indices then two attribute bytes. ~128 per tileset; tilesets
  are outdoor / indoor / caves / title (+ others).
  Bytes 4-5 form a little-endian **tile attribute word** (`attr_a | attr_b<<8`).
  **Passability is per movement mode, and it is POSITIONAL.** The OBJECT's collision byte (entity
  offset 2) `& 7` picks the mode at `checkTileCollision` bank00:`$190f`. Modes 2/3/4 are a single
  mask on the tile word (`$100` / `$400` / `$200`); mode 0 passes everything and 6/7 block. But
  **land (1) and water (5) are two-stage** and the second stage is a HALF-TILE test:
  the coordinates are 8-pixel tiles (`getObjectPositionAndCollisionInfo` bank00:`$0678` gives
  `D=(y/8)-2`, `E=(x/8)-1`) while a metatile is 16 pixels, so `D&1`/`E&1` select the quadrant.
  Land: `$30` open · `$10` alone passable iff `(D&E)` odd · `$20` alone the same after `inc D` ·
  `$00` **not blocked** but decided by `getDoorStatus` (`$1991`). Water is the same shape with
  `$c0`/`$80`/`$40`, testing `D` alone. `checkObjectTileCollisions` (`$18c0`) ANDs the words of the
  **two horizontally adjacent** metatiles before any of this. Transcribed in `src/world/collision.h`;
  `tools/collision_classes.py` reports all 8 branches reached over 1864 metatiles. The player and
  enemies are all mode 1. `attr_a & $30` alone is the first stage only — it is what
  `rom_data.h renders_as_floor()` still uses, deliberately, as a rendering judgement.
  **The DX patch edits the metatile tables**, so collision must be read from the BASE ROM.
- Entities: `wObjectRuntimeData` @ `$c200`, 16 bytes × 20 slots. **The player is slot 4**, created
  with collision byte `$c9` (`createPlayerObject`, bank01:5090). Unused slots stay parked at
  (248,0) with their facing byte set, so "in use" ≠ "on screen".
  `00` facing (bit0 E, bit1 W, bit2 N, bit3 S; `$ff` unused) · `01` speed · `02` collision flags ·
  `04` Y · `05` X · `06-07` metasprite pointer · `08-09` shadow OAM address.
- Input: the game's `updateJoypadInput` (bank02:4239) returns newly-pressed in **B** but leaves the
  **held** state in **C**, and several callers use C — so dialogue advance is level-triggered. That
  is authentic, not a port defect; see the issue catalog.
- Map header (11 B at 08:4000): `dw gfx` with the bank folded in — **a stored value below `$4000`
  means bank 0C** (`addr + $4000`), otherwise bank 0B; `db ?`; `dw metatiles` (bank 08);
  `db metatile_count`; `db room_bank`; `dw rooms`; `db ?`, `db ?`.
- Room pointer table: `db encoding, rle_size, **height**, **width**` (height first —
  `loadMap` bank00:272b), then `width*height` pairs of (script ptr, tile ptr).
- Encoding 0 = RLE: the tile pointer is the metatile stream.
- Encoding 1 = template: **one shared RLE stream** at `room_addr+4` for the whole map; room entries
  at `+4+$1a` (stride 4: `dw script, dw room data`); room data is 4 door bytes then
  `(metatile, row<<4|col)` override pairs ended by `$ff`. Doors come from a 3×4×2 metatile table at
  `room_addr+6`, written via `doorMetatileLocation` (bank00:`$221d`). Decodes exactly.
- Doors write fixed cells (`doorMetatileLocation`, bank00:221d): N (4,0)+(5,0), S (4,7)+(5,7),
  W (0,3)+(0,4), E (9,3)+(9,4).
- Room RLE: a byte with bit 7 set expands to `value & $7f` repeated `rle_size` times.
- Coordinates: 8×8 tile, 16×16 metatile. Room height in tiles at `wRoomHeightInTiles`.
- A room is **10×8 metatiles** = 160×128 px, exactly one screen. `wRoomTiles` is 80 bytes.
- Name entry: `nameEntryInputOptions` (bank02) is a 9×9 grid; its last cell `<SPEL>` is a usable
  character, **not** an END marker. Max name length 4 (`wNameEntryNameLength`). See issue #7.

## Where is X? (quick index)

- **ROM/patch loading** → `src/core/rom_source.cpp:load_roms`
- **Foundation gate** → `scripts/build-rom.sh`
- **Symbol addresses** → `third_party/FFA-Disassembly/rom.sym` (built, not committed)
- **WRAM layout** → `third_party/FFA-Disassembly/src/memory.asm` (387 named symbols)
- **Map/room data** → `third_party/FFA-Disassembly/src/data/map/`
- **Guest machine / hooks / saves** → `src/gb/machine.cpp`
- **Live world state** → `src/game/state.cpp:StateView::sample`
- **Play the game** → `./run.sh`  ·  **replay a session** → `./run.sh --replay <log>`
- **State-view gate** → `./scripts/check-state.sh` (replays `tests/fixtures/*.log`, 2 fixtures)
- **Extraction gate** → `./scripts/check-extract.sh` (pixels, 2 fixtures + the harvest grid corpus: 196 room-visits over 10 maps)  ·  **dump a room** → `tools/extract/dump_room.py`
- **Coverage sweep** → `tools/extract/sweep.py` (all 1100 rooms)
- **Decompile SM83 to C** → `./scripts/ghidra-decomp.sh <hex-addr>...` (output under scratch/decomp/, created on demand)
  (one-time: `./scripts/ghidra-setup-sm83.sh` — Ghidra ships no SM83, and Z80 is NOT a substitute)
- **Harvest ground truth** → `./scripts/explore.sh [--dx]` (play; rooms + palettes recorded as you go)
  or headless: `ffa --load-state <s> --wander --harvest <out>`
- **Character sprites** → `--dump-oam`/`--dump-vram` then `tools/extract/compose_sprites.py`
- **DX colour** → `--dx --dump-palettes`  ·  **isolate CGB faults** → `--cgb` on the base ROM
- **Symbol lookup** → `src/gb/symbols.cpp:SymbolTable::find`
- **Registry CLIs** → `tools/info.py`, `tools/re_frontier.py`, `tools/catalog.py`, `tools/codemap.py`
