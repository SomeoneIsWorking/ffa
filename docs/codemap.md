# Codemap

The single-page answer to **what is where, what's done, what's missing.**
Update the relevant row in the SAME commit that changes a subsystem.

Legend: ✅ done (verified on real data) · 🟡 partial (documented gap) · 🔬 built/parsed but not wired · ⬜ missing.

## What this project is

SameBoy's core runs the player's real ROM, so game logic is byte-exact. The renderer does not read
Game Boy video memory — it reads *semantic* state (room, metatiles, the 20 entity slots) from known
WRAM addresses and draws a 3D HD-2D diorama from data extracted out of the ROM. Native C++ then
replaces original routines one at a time through a symbol-keyed hook table.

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
| World coverage | ✅ | `tools/coverage.py`, `src/probe/room_harvest.cpp` | Reads every room anyone has walked into (`scratch/harvest/`) back against the ROM decode and reports, with denominators: how many agree (**49 of 52 room-visits exactly**; the 3 that differ are overlay/door cells), whether the DX image lays rooms out the same as the base ROM (**claim C024** — it does), per-map coverage (rooms walked, on DX, with palette indices, with COLOURS), how much of each map's metatile set is authored, and **where to walk next**. `--check` exits non-zero on a mismatch. Refuses loudly when the harvest directory or the ROM is missing rather than reporting an empty world as clean. |
| Data extraction | 🟡 | `tools/extract/ffa_rom.py` | Map headers, metatile tables, RLE room grids and background tilesets decode and are verified against the running game. All 1100 rooms decode, both encodings. **Every room harvested from the running game matches exactly — 15/15 rooms, 1200/1200 cells.** 1085 rooms decoded but unvisited. Character sprites come from live OAM+VRAM (`compose_sprites.py`), not static extraction — see the design note. Text/scripts not started. |
| DX palettes | ✅ | `src/gb/machine.cpp`, `--dx --dump-palettes` | The DX image renders correctly in full colour and its 61/64 CGB palette entries are dumpable per scene. Needed the IPS expansion-padding fix (`$00`, not `$ff`). |
| Game state view | ✅ | `src/game/state.cpp`, `src/probe/session_checks.cpp` | Binds 21 symbols; room grid, coords, doors, player stats and the entity table verified against real gameplay by `scripts/check-state.sh`. **Player is object slot 4** (ROM: `createPlayerObject` `ld C,$04`, collision `$c9`). Entity table corroborated across 7 objects incl. 5 enemies. Unverified: struct bytes `0b-15`, and metasprite pointers are read but not yet resolved to graphics. |
| Persistence | ✅ | `src/gb/machine.cpp` | Battery `.sav` (portable, 512 B for MBC2) and SameBoy save states. Round-trip verified; both refuse missing files loudly. |
| Interactive shell | ✅ | `src/app/window.cpp`, `src/app/scene_assets.cpp`, `run.sh` | SDL3 window at integer scale, keyboard + gamepad, F5/F9 state, F2 screenshot. Draws the reference picture, and **TAB switches to the live 3D diorama** (`set_alt_view`). `scene_assets.cpp` finds and loads everything the diorama needs — ROM tables, shape table, art, models — once, instead of the two verbatim copies main.cpp used to carry. |
| Input recording | ✅ | `src/app/input_log.cpp` | Change-only text log; replay is deterministic (verified: identical screenshot hashes across runs). Rejects empty/unparsable/out-of-order logs. |
| Metatile collision | 🟡 | `src/world/collision.cpp`, `tools/collision_classes.py` | The rule is transcribed branch by branch from `checkTileCollision` (bank00:`$190f`), including the **half-tile second stage** the first pass missed, and the pixel→tile conversion is read from `$0678` rather than fitted. 8 of 8 branches reached over 1864 metatiles. **Checked against real play** by `scripts/check-collision.sh` — 361 moves, 0 forbidden — but **0 of them crossed a half-tile cell**, so real play has verified the coordinate chain and the first stage only. `getDoorStatus` (which decides 1040 of 1864 metatiles) is unread — `tile_collision()` returns a distinct `kDoorDependent` there rather than guessing. |
| World data (C++) | ✅ | `src/world/rom_data.cpp` | Map headers + metatile attributes for the renderer; mirrors the verified Python pipeline. Refuses a ROM that is not the supported image. |
| Metatile heights | ⬜ | _planned: tools/tileauthor/_ | ~600 entries auto-derived then hand-authored. Colour is solved; height/material is not started. |
| HD-2D renderer | 🟡 | `src/render/diorama.cpp`, `src/world/metatile_shapes.cpp` | SDL_GPU/Vulkan, perspective camera. Every picture the game draws is used **unmodified**, either lying **flat** on the ground or **standing up** facing the camera — nothing is extruded and no vertical face is ever painted, because a top-down metatile contains no picture of the object's side. Which one, and each object's footprint, is **hand-authored** in `data/diorama/shapes.txt` (re-read live whenever it changes); adjacent cells sharing a `group=` merge into ONE object, so a rock formation or a bed is one picture rather than sliced per cell. Terrain art, palettes, VRAM bank and flips come from the **live BG tilemap** — ROM metatile tile numbers index a per-map graphics set the game allocates into VRAM on first use, so they are not slots (claim C020, issue #32). Characters are camera-facing billboards from live OAM+VRAM, 8x16 halves stacked correctly, all 8 OBJ palettes. Renders offscreen + reads back so frames are checkable headlessly (`--diorama <png>`); verified against the game's own frame on both DX and DMG. `--tune` prints the room grid, the ROM's class per metatile and what is still unauthored. **Only maps $03 and $0d are placed** — everywhere else lies flat, counted on every render. **Hand-designed art works end to end**: `art=`/`ground=` name a PNG under `data/diorama/art/`, read by the project's own PNG reader (`src/core/png.cpp`, full inflate, self-tested) into an RGBA atlas drawn by its own alpha-tested pass. **Three cameras** (`src/render/camera_rig.cpp`, after gen1recomp's voxel mod): `room` frames the whole room as before, `follow` tracks the player from behind, `first` looks through their eyes with their own billboard hidden. The camera anchors to the player's OWN billboard — the sprite builder matches the player entity to a character group within 16 px and returns that group's anchor — so the camera and the character cannot disagree. Yaw, pitch and zoom are the viewer's (C/Q/E/R/F/-/=/0 in the window, `--camera-mode` and `--camera-yaw` headless); the pose smooths toward its target and CUTS on a room change. `camera_basis()` is public and unit-tested because a NaN basis draws a blank frame that looks like a camera pointed at nothing (issue #34). **Hand-woven models** (`model model=NAME`, `src/world/vox_model.cpp`): where a 16x16 top-down tile cannot state an object's shape — a stool's legs, a pot's belly — the object is sculpted voxel by voxel in MagicaVoxel's `.vox` format under `data/diorama/voxels/`, in the room's own four shades. The reader is the project's own (chunked, self-tested, refuses a file with no palette rather than inventing one); `tools/vox/weave.py` writes a `.vox` from a plain-text layer plan so a model is reviewable in a diff. One model voxel is 1/16 of a cell, so a model's own size states its footprint; it is centred on its footprint and nothing is scaled to fit. **The author weaves the SHAPE and the game supplies the SURFACE**: `paint=tile` (the default) colours every voxel with the pixel of the game's own metatile standing above it, so a model is the game's object converted to voxels rather than an independent drawing — right on the base image and on the coloured DX image, following the scene's palette. `--weave $XX` writes a starting plan seeded from the pixels the game is drawing, with the tile's picture as a comment to carve against and one HEIGHT per pixel, which is the only thing a human has to supply. `paint=game`/`paint=own` remain for shapes that do not line up with the tile — `floor=$xx` names the tile beneath it so a woven pot does not stand on a painted one. Models hot-reload like the placement file. A model spans its `group=`, so the bed — two metatiles, because the ROM gives its head and foot different passability — is ONE model. Map $03's bed, stool and pots are woven; everything else is still the game's own pixels extruded. **Voxels are the primary technique** (`voxel h= raise=`, after gen1recomp's `voxel_world`): each PIXEL of the game's own tile becomes a column, and every face — top and sides — samples that same pixel, so a solid voxel has no side artwork to invent and the silhouette is the object's real pixel outline. `--tune` prints each metatile's colour-index histogram with resolved RGB, which is what `raise=` needs. The `art=` seam (PNG -> RGBA atlas -> its own alpha-tested pass, `src/world/art_assets.cpp`) still works and is documented, but NOTHING uses it: a set of hand-drawn assets was built and then deleted, because voxels of the game's own pixels beat it everywhere it was tried. |
| Reimpl. checks | 🟡 | `src/probe/collision_check.cpp`, `src/probe/trace_points.cpp`, `scripts/check-collision.sh` | Asks whether a reimplemented ROM rule agrees with what the game **actually did**, which is what separates a transcription from a verification. First subject: the tile-collision rule — replay real play and require every move the game made to be one `src/world/collision.h` permits. **361 moves across both fixtures, 0 forbidden**, and the check DISCRIMINATES: the old one-stage rule fails the same fixtures with 26 disagreements (doorway cells the player walked through). One-directional on purpose — "did not move" has confounders the probe cannot see. **The direction inference is DISTRUSTED** (instrument I006): the guest's movement byte carries several direction bits at once and the dispatcher picks one by priority, so the probe can test a cell the game never evaluated — a PASS is a change detector, not verification. Fix that before citing it. `src/probe/trace_points.cpp` (`--trace`, instrument I007) is the read-only guest register trace that caught it, and it is trusted. |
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
- **Extraction gate** → `./scripts/check-extract.sh`  ·  **dump a room** → `tools/extract/dump_room.py`
- **Coverage sweep** → `tools/extract/sweep.py` (all 1100 rooms)
- **Decompile SM83 to C** → `./scripts/ghidra-decomp.sh <hex-addr>...` (output under scratch/decomp/, created on demand)
  (one-time: `./scripts/ghidra-setup-sm83.sh` — Ghidra ships no SM83, and Z80 is NOT a substitute)
- **Harvest ground truth** → `./scripts/explore.sh [--dx]` (play; rooms + palettes recorded as you go)
  or headless: `ffa --load-state <s> --wander --harvest <out>`
- **Character sprites** → `--dump-oam`/`--dump-vram` then `tools/extract/compose_sprites.py`
- **DX colour** → `--dx --dump-palettes`  ·  **isolate CGB faults** → `--cgb` on the base ROM
- **Symbol lookup** → `src/gb/symbols.cpp:SymbolTable::find`
- **Registry CLIs** → `tools/info.py`, `tools/re_frontier.py`, `tools/catalog.py`, `tools/codemap.py`
