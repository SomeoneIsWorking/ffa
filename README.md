# ffa — Final Fantasy Adventure, HD-2D

A native PC game of *Final Fantasy Adventure* (Game Boy, 1991) rendered as a full HD-2D diorama:
perspective camera, hand-authored voxel models, billboard sprites, dynamic lighting, depth of field
and tilt-shift. Source pixels are never procedurally extruded into geometry.

**This project ships no game content.** No ROM, no patch, no extracted graphics, audio or text is
stored in this repository. You supply your own legally obtained files; everything else is generated
on your machine and kept in a private cache.

## Requirements

- Clang 20 or newer with C++23 support, clang-format, clang-tidy, CMake 3.24+, Ninja
- SDL3 (3.4+)
- Your own copy of **Final Fantasy Adventure (USA)** — 256 KiB, sha1 `8b93c55e…`
- Optional **FFA DX** IPS colour patch for the coloured HD-2D target; the base-ROM presentation
  works without it

## Getting started

```sh
git clone --recurse-submodules <this repo>
cp .env.example .env      # then point FFA_ROM at your ROM
./run.sh                  # builds if needed, then plays
./run.sh --vanilla        # original per-frame room-scroll cadence and 2D start view
```

`run.sh` keeps everything in `scratch/` (gitignored): your battery save (`ffa.sav`, an ordinary
`.sav` that works in any emulator), an F5/F9 snapshot slot, and a replayable input log of every
session. Enhanced gameplay and the diorama are the default; `--vanilla` preserves the original
Game Boy room transitions and starts in the reference view. In the window: **Esc** (or F1) toggles its RmlUi controls ·
**TAB** switches to the 2D reference picture · **F5** saves state · **F9** loads state · **F2**
takes a screenshot · **P** pauses. Close the window to quit.

It is built live from the running game — the room from WRAM, colour from the DX palettes,
characters from OAM — so it follows the game wherever you walk. The RmlUi panel changes DX colour,
camera mode and angle, lighting, fog, contact shadows, depth of field, bloom and vignette live.
Enhanced mode treats the ROM's four room-scroll states as an internal load operation and returns
only the settled destination as the next presented step. Vanilla presents those frames unchanged.

Because the guest machine is deterministic, a recorded log replays exactly — which is how gameplay
becomes a regression fixture rather than an anecdote:

```sh
./run.sh --replay scratch/saves/session-*.log        # watch it back
./build-clang/ffa --headless --replay <log> --dump-state # faithful vanilla diagnostic cadence
./build-clang/ffa --headless --gameplay enhanced --replay <log> --dump-state
```

Instead of `.env` you may simply drop `rom.gb` (and `ffa-dx.ips`) into the project directory — both
mechanisms always work. Content is identified by SHA-1; anything else is rejected rather than
decoded with addresses that would silently be wrong for it.

The guest-independent native slice is also available with only the base FFA ROM and checked-in
authoring:

```sh
./build-clang/ffa-native-world --play
./build-clang/ffa-native-world --out scratch/screenshots/native.png
```

It does not read an AoM archive or generated AoM cache. The current slice covers FFA directional
movement, authored terrain/climbs, FFA player art, and the HD-2D camera; combat, progression,
events, saves, and the full actor set are still being migrated.

## How it works

The original game logic is not reimplemented and not guessed at. [SameBoy](https://github.com/LIJI32/SameBoy)'s
core (vendored unmodified) runs your real ROM, so combat, AI, scripting and physics are byte-exact
from the first frame. Its boot ROM is SameBoy's own MIT one, assembled from source during the build
— no Nintendo boot ROM is used or needed. The renderer
does not read the Game Boy's video memory — it reads *semantic* world state (which room, which
metatile, where each of the 20 entity slots is) directly from known WRAM addresses, and draws a 3D
diorama from data extracted out of your ROM.

Presentation on top of that is native C++ — smooth sub-pixel movement, a continuous camera, no
sprite-per-line limit — reached through a symbol-keyed hook table that keeps the original code
runnable alongside as an A/B reference. The hook's `verify` mode is what proves a C++ body computes
what the routine it mirrors does; swapping one in for real is reserved for changes that are *meant*
to change the game, because a native body that returns in fewer cycles than the ROM's does not
leave the game unchanged even when its answer is identical.

Addresses and symbols come from the [FFA-Disassembly](https://github.com/daid/FFA-Disassembly)
project, vendored as a submodule. `scripts/build-rom.sh` reassembles it and proves the result is
byte-identical to the ROM you are running — if that gate fails, nothing built on top of it is
trusted.

## Layout

| Path | Role |
| --- | --- |
| `src/core/` | ROM provisioning, config, logging |
| `src/gb/` | the guest machine (SameBoy Core) and the ROM symbol table |
| `src/hooks/` | symbol-keyed native override registry |
| `src/game/` | native view of live game state, read from WRAM by symbol |
| `src/world/` | extracted maps, metatiles, heights, materials |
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
FFA_LUCENT_DEBUG=boot,cpu,render ./build-clang/ffa      # or 'all'
FFA_LUCENT_LOG_FILE=scratch/logs/ffa.log ./build-clang/ffa
```

## Verification

```sh
./scripts/build-rom.sh     # foundation gate: disassembly rebuilds your exact ROM
./scripts/check-state.sh   # replays a recorded session; state view must match the running game
./scripts/check-extract.sh # ROM-decoded maps/tiles must match the running game
./scripts/verify.py        # format, structure, Clang build, tests, selftest and clang-tidy

# boot the real game headless and dump what it drew
./build-clang/ffa --headless --frames 600 --screenshot scratch/screenshots/title.png

# read live world state out of the running game
./build-clang/ffa --headless --frames 600 --dump-state

# bring your own save; .sav files are interchangeable with other emulators
./build-clang/ffa --load-sav mysave.sav
```

## Licence

The code in this repository is MIT, as are both vendored submodules
([SameBoy](https://github.com/LIJI32/SameBoy), Expat licence) and the boot ROM built from SameBoy's
sources. It contains no Square Enix material. *Final Fantasy Adventure*
and *Seiken Densetsu* are trademarks of their respective owners; this project is unaffiliated.
