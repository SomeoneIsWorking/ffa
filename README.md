# ffa — Final Fantasy Adventure, HD-2D

A native PC game of *Final Fantasy Adventure* (Game Boy, 1991) rendered as a full HD-2D diorama:
perspective camera, the tilemap extruded into real 3D geometry, billboard sprites, dynamic lighting,
depth of field and tilt-shift.

**This project ships no game content.** No ROM, no patch, no extracted graphics, audio or text is
stored in this repository. You supply your own legally obtained files; everything else is generated
on your machine and kept in a private cache.

## Requirements

- A C++23 compiler (GCC 16 / Clang 20 or newer), CMake 3.24+, Ninja
- SDL3 (3.4+)
- Your own copy of **Final Fantasy Adventure (USA)** — 256 KiB, sha1 `8b93c55e…`
- Optional: the **FFA DX** IPS colour patch, which supplies the GBC palettes used as the colour
  baseline for HD-2D materials

## Getting started

```sh
git clone --recurse-submodules <this repo>
cp .env.example .env      # then point FFA_ROM at your ROM
cmake -S . -B build -G Ninja && cmake --build build
./build/ffa
```

Instead of `.env` you may simply drop `rom.gb` (and `ffa-dx.ips`) into the project directory — both
mechanisms always work. Content is identified by SHA-1; anything else is rejected rather than
decoded with addresses that would silently be wrong for it.

## How it works

The original game logic is not reimplemented and not guessed at. An embedded SM83 core runs your
real ROM, so combat, AI, scripting and physics are byte-exact from the first frame. The renderer
does not read the Game Boy's video memory — it reads *semantic* world state (which room, which
metatile, where each of the 20 entity slots is) directly from known WRAM addresses, and draws a 3D
diorama from data extracted out of your ROM.

From there, native C++ progressively replaces the original routines one at a time — smooth
sub-pixel movement, a continuous camera, no sprite-per-line limit — through a symbol-keyed hook
table that keeps the original code runnable alongside as an A/B reference.

Addresses and symbols come from the [FFA-Disassembly](https://github.com/daid/FFA-Disassembly)
project, vendored as a submodule. `scripts/build-rom.sh` reassembles it and proves the result is
byte-identical to the ROM you are running — if that gate fails, nothing built on top of it is
trusted.

## Layout

| Path | Role |
| --- | --- |
| `src/core/` | ROM provisioning, config, logging |
| `src/sm83/` | CPU, MBC2 mapper, timers, interrupts, timing-only PPU |
| `src/hooks/` | symbol-keyed native override registry |
| `src/game/` | native view of live game state, read from WRAM by symbol |
| `src/world/` | extracted maps, metatiles, heights, materials |
| `src/render/` | SDL3 GPU diorama renderer |
| `tools/` | ROM extraction, symbol generation, metatile authoring |
| `third_party/FFA-Disassembly/` | submodule — the address/symbol ground truth |
| `docs/` | codemap, claims/instruments registry, issue catalog, RE frontier |

## Diagnostics

Everything goes through one channel-gated logger. No ad-hoc prints.

```sh
FFA_LUCENT_DEBUG=boot,cpu,render ./build/ffa      # or 'all'
FFA_LUCENT_LOG_FILE=scratch/logs/ffa.log ./build/ffa
```

## Verification

```sh
./scripts/build-rom.sh     # foundation gate: disassembly rebuilds your exact ROM
cmake --build build && ctest --test-dir build
./build/ffa --selftest
```

## Licence

The code in this repository is MIT. It contains no Square Enix material. *Final Fantasy Adventure*
and *Seiken Densetsu* are trademarks of their respective owners; this project is unaffiliated.
