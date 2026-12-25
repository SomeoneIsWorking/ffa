# ffa: Final Fantasy Adventure in 3D

A remake of *Final Fantasy Adventure* (Game Boy, 1991) as a miniature diorama: FFA's own pixel art on a world built by hand in
3D, with cliffs, vines, waterfalls and rooms you look down into. The rules, enemies, bosses, spells, dialogue, music and sound
follow the original, whose picture and data are read from your own copy of the game.

![The Game Boy room turns into the same room in 3D](docs/media/from-game-boy-to-3d.webp)

**[Watch the teaser on YouTube](https://youtu.be/nRwxFWlt3cY)** (44 seconds)

| | |
|---|---|
| ![A walk under a waterfall](docs/media/waterfall.webp) | ![The Mana Tree](docs/media/mana-tree.webp) |
| ![A fight in a lava cave](docs/media/fight.webp) | ![Fire cast at a dragon](docs/media/dragon.jpg) |
| ![A town in colour](docs/media/town.jpg) | ![The same town in the Game Boy's shades](docs/media/town-game-boy-shades.jpg) |
| ![Hills, vines and a hut above a lake](docs/media/hills.jpg) | ![A bridge over the clouds](docs/media/viaduct.jpg) |
| ![An underground waterway](docs/media/vault.jpg) | ![On a ship's deck](docs/media/ship.jpg) |

All pictures are from the remake as it runs now. It is still in development.

**Bring your own ROM.** Apart from the screenshots above, the repository holds no ROM, patch, graphics, music or dialogue of the game. You need your own copy of
*Final Fantasy Adventure (USA)*: 256 KiB, SHA-1 `8b93c55e…`. The game asks for it on the first start (a ROM or a ZIP), checks it and
keeps it in its private folder.

## State

All of FFA's rooms are built, on the overworld, in the towns and in the castles and caves, and every story script, boss, weapon and
spell is in. A scripted player has played the story from New Game to The End, in
stages and with help (it was healed, given some gold, and loaded a save a few times). No person has played it from start to end yet. [docs/project-state.md](docs/project-state.md) lists what is verified and what is missing.

It differs from the original on purpose in a few places: items stack, locked doors ask before they use a Key, special keys work from
the pack, and there are wheels for weapons and magic ([docs/plans/0195](docs/plans/0195-handier-than-the-original.md)). The options menu switches
between the Game Boy's four shades and a colour palette made for this remake, and between FFA's status bar and a minimal one that shows
only what has just changed or runs low. Its Expert difficulty softens the hardest early enemies and strengthens the later ones.

## Playing

Download it from the [latest release](https://github.com/SomeoneIsWorking/ffa/releases/latest):

| system | file | how to start it |
|---|---|---|
| Windows (64-bit) | `ffa-…-windows-x64.zip` | unpack it and open `ffa.exe`. It is not signed, so Windows may ask: More info, then Run anyway |
| macOS | `ffa-…-macos.zip` | unpack it and open `ffa.app`. It is not notarised, so the first time allow it in System Settings, Privacy & Security, Open Anyway |
| Linux (x86-64) | `ffa-…-x86_64.AppImage` | make it executable and open it |
| Android 7 or newer | `ffa-…-android.apk` | open it on the phone or tablet and allow the install |

On the first start, choose your copy of the game: the `.gb` file or a ZIP with it. On a phone or tablet, buttons appear on the screen; they
step aside when a controller is used.

| action | key | gamepad |
|---|---|---|
| walk | arrows | d-pad or left stick |
| attack | Z | A |
| back | X | B |
| use the item | C | X |
| cast | V | Y |
| swing the Mattock | S | right shoulder |
| weapon wheel | hold A | left shoulder |
| magic wheel | hold D | left trigger |
| menu, saving | M | start |
| options | Escape | back |

### From the source

You need [uv](https://docs.astral.sh/uv/) and a build of the [maintained LÖVE fork](https://github.com/SomeoneIsWorking/love), either in
`../../love/build/love` or named by `LOVE_BIN`.

```sh
git clone --recurse-submodules https://github.com/SomeoneIsWorking/ffa
./run.sh
```

A ROM can also be given with `--rom`, with `FFA_ROM` in `.env`, or as `rom.gb` in the project folder.

## How it works

The game is LÖVE and Lua. It never runs the original program: its rules are written anew after the
[disassembly](https://github.com/SomeoneIsWorking/ffa-disassembly) (our fork of [daid's](https://github.com/daid/FFA-Disassembly), which also holds our
notes on the game), and tables, art, scripts and music are decoded from your ROM when it starts. The world is in
`data/diorama/`: hand-written stage files for the open places and one file for each castle or cave.

A second program, in C++ with [SameBoy](https://github.com/LIJI32/SameBoy), runs the real ROM beside the game's rules and compares them step by step.
It is a tool for development, not part of the game.

| Path | Role |
| --- | --- |
| `love/`, `main.lua`, `conf.lua` | the game |
| `data/diorama/`, `data/palettes/` | the hand-made world and colours |
| `run.sh`, `bootstrap.py` | the launcher |
| `src/`, `tests/`, `CMakeLists.txt` | the C++ comparison program and its tests |
| `tools/`, `scripts/` | checks, comparisons, captures, the scripted player |
| `third_party/` | submodules: the disassembly and SameBoy |
| `docs/` | goals, state, plans, issues and the [map of the code](docs/codemap.md) |

## Checks

```sh
luajit love/selftest.lua                       # the game's own tests; reads the ROM the next script builds
./scripts/build-rom.sh                         # rebuilds the ROM from the disassembly and proves it is yours, byte for byte
uv run --frozen python tools/check_love_project.py
uv run --frozen python scripts/verify.py       # everything, with the C++ program
```

## Licence

The code and the hand-made world in this repository are MIT. [SameBoy](https://github.com/LIJI32/SameBoy) is under the Expat licence;
the disassembly states no licence of its own and is only used as a reference while developing. *Final Fantasy Adventure* and
*Seiken Densetsu* are trademarks of their respective owners; this project is not affiliated with them.

Built with AI assistance (Claude and other LLMs).
