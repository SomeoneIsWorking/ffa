# Codemap

The single-page answer to **what is where, what's done, what's missing.**
Update the relevant row in the SAME commit that changes a subsystem.

Legend: ✅ done (verified on real data) · 🟡 partial (documented gap) · 🔬 built/parsed but not wired · ⬜ missing.

## What this project is

An embedded SM83 core runs the player's real ROM, so game logic is byte-exact. The renderer does
not read Game Boy video memory — it reads *semantic* state (room, metatiles, the 20 entity slots)
from known WRAM addresses and draws a 3D HD-2D diorama from data extracted out of the ROM. Native
C++ then replaces original routines one at a time through a symbol-keyed hook table.

Ordered RE progress lives in [`re-frontier.md`](re-frontier.md); proven facts and tool
trustworthiness in [`info/`](info/); past bugs and dead ends in [`issues/`](issues/).

## Subsystems

| Subsystem | Status | Where | Gap / next |
|---|---|---|---|
| ROM provisioning | ✅ | `src/core/rom_source.cpp` | Finds base ROM + optional DX patch via `--rom`/env/dotenv/drop-in, verifies SHA-1, applies the IPS in memory. Every failure enumerates all locations searched. |
| SHA-1 / IPS | ✅ | `src/core/sha1.cpp`, `src/core/ips.cpp` | Both tested against published vectors and against inputs that MUST be rejected. |
| Disassembly gate | ✅ | `scripts/build-rom.sh` | Reassembles the submodule and proves byte-equality with the player's ROM; emits `rom.sym` (10,795 symbols). Validated in both directions. |
| Symbol table | ⬜ | _planned: tools/symbols/_ | `rom.sym` → C++ table for hooks and the state view. |
| SM83 machine | ⬜ | _planned: src/sm83/_ | CPU, MBC2 + 512×4-bit save RAM, timer, joypad, interrupts, timing-only PPU. Gate: lockstep vs headless mGBA. |
| Reference rasteriser | ⬜ | _planned: src/sm83/_ | An *instrument* for verifying extraction and the state view, plus "classic mode". Must be validated against mGBA before anything is proven with it. |
| Data extraction | ⬜ | _planned: tools/extract/_ | Maps, rooms (RLE), metatiles + collision, tilesets, metasprites, text, scripts. |
| DX palettes | ⬜ | _planned: tools/extract/_ | Palette tables in the DX image are **not yet located** — real RE work, not a lookup. |
| Game state view | ⬜ | _planned: src/game/_ | Player, 20 entity slots, room/map read from WRAM by symbol. |
| Metatile heights | ⬜ | _planned: tools/tileauthor/_ | ~600 entries auto-derived then hand-authored. |
| HD-2D renderer | ⬜ | _planned: src/render/_ | SDL3 GPU diorama, billboards, lighting, DOF/bloom/tilt-shift. |
| Native overrides | ⬜ | _planned: src/hooks/_ | Symbol-keyed, original body kept runnable as an A/B reference. |
| Audio | ⬜ | _planned: src/audio/_ | APU synthesis from the ROM's channel programs. |

## Ground truth (established, do not re-derive)

- Base ROM: `SEIKEN DENSETSU`, 256 KiB, 16 banks, **MBC2+battery**, DMG-only.
  sha1 `8b93c55ee2660c60cf86dd70058f96ace98782c8`.
- DX IPS: 1451 records → 1 MiB, 64 banks, MBC5, CGB-only (`0xC0`). Patched sha1 `f47e6ca7…`.
- World: 16 maps → grids of rooms (map 00 is 16×16). Per room: a script/object table pointer and an
  RLE metatile stream. `third_party/FFA-Disassembly/src/data/map/` (11-byte headers, `*_rooms.asm`).
- Metatiles: 6 bytes — four 8×8 tile indices plus collision. ~128 per tileset; tilesets are
  outdoor / indoor / caves / title (+ others). `third_party/FFA-Disassembly/src/data/metatiles.asm`.
- Entities: `wObjectRuntimeData` @ `$c200`, 16 bytes × 20 slots.
  `00` facing (bit0 E, bit1 W, bit2 N, bit3 S; `$ff` unused) · `01` speed · `02` collision flags ·
  `04` Y · `05` X · `06-07` metasprite pointer · `08-09` shadow OAM address.
- Coordinates: 8×8 tile, 16×16 metatile. Room height in tiles at `wRoomHeightInTiles`.

## Where is X? (quick index)

- **ROM/patch loading** → `src/core/rom_source.cpp:load_roms`
- **Foundation gate** → `scripts/build-rom.sh`
- **Symbol addresses** → `third_party/FFA-Disassembly/rom.sym` (built, not committed)
- **WRAM layout** → `third_party/FFA-Disassembly/src/memory.asm` (387 named symbols)
- **Map/room data** → `third_party/FFA-Disassembly/src/data/map/`
- **Registry CLIs** → `tools/info.py`, `tools/re_frontier.py`, `tools/catalog.py`, `tools/codemap.py`
