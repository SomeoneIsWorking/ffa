---
id: 190
title: Read guest addresses from the disassembly's symbol file instead of writing them by hand
status: planned
created: 2026-12-23
state_items: S005
---

## Request

On 2026-12-23 the user asked which ports have not split their reverse-engineering work into a decomp repository, and to get
that moving. For this port: fork the disassembly, move our notes and names there, pin the fork, and plan the generated addresses.

The first part is done: `third_party/FFA-Disassembly` is `SomeoneIsWorking/ffa-disassembly`, at upstream's `fadd270` plus our notes and one label.
It rebuilds the user's ROM byte for byte with rgbds 1.0.4. What concerns Adventures of Mana stays here (`docs/aom-correspondence.md`,
`docs/prior-art.md`, `docs/port-frontier.md`), because it is another game's data.

## Design

`scripts/build-rom.sh` already writes `rom.sym`, 10,795 symbols, and the C++ side already looks addresses up in it by name. The LÖVE side, which is the
product, still has them by hand. The game runs straight from its source tree and the player has no disassembly, so:

- one tool reads a list of the symbols the port uses and `rom.sym`, and writes `love/assets/guest_addresses.lua`: bank, CPU address and file offset per name;
- the file is tracked, since it holds names and numbers only, and the gate regenerates it and refuses a difference;
- each user reads `Guest.npcDataTable.file_offset` instead of a literal. A name the symbol file lacks is refused.

The reader of rgbds symbol files goes to the shared framework if a second Game Boy port wants it.

## Replaced, in order

1. ROM tables: `love/assets/` npc, npc_spawn, item_tables, vendor_inventories, progression, projectile, attack, player, script_pointers, hud_tiles, map_header.
2. The script opcode handlers in `love/assets/room_story_program.lua`.
3. Sound: `love/assets/` music_program, apu_program; `love/game/` music_state, music_player, channel1_restore.
4. RAM names in `love/oracle/save_contract.lua`, and the oracle producers' literals in `src/app/`.
5. Not replaced: the DX hack's own addresses in `src/app/native_*.cpp`, which no symbol file names.

Until then a new address goes to the disassembly first, as a label or in its `docs/our-names.md`.
