---
id: C002
kind: claim
status: holds
created: 2026-08-06
tags: machine,sameboy
depends: src/gb/machine.cpp, src/gb/symbols.cpp
---

## Claim

The player's real Final Fantasy Adventure ROM boots and runs correctly on the embedded SameBoy core, and live world state is readable from guest WRAM by symbol name.

## Evidence

build/ffa --headless --frames 600 renders the title screen pixel-correctly (scratch/screenshots/title.png: 'Final Fantasy ADVENTURE / New Game / Continue / (c)1991 SQUARE SOFT'). rom.sym resolves 10,795 symbols (475 WRAM). Independent cross-check: the state view reports wMapNumber=$07 at the title, and the disassembly's headers.asm independently says mapHeader_07 uses tilesetGfxTitle/metatilesTitle. Scripted input advances the game (title -> New Game -> opening story), with wMainGameState/Flags changing accordingly.

## What would falsify it

a screenshot that is flat (the run always prints its distinct-colour count), the symbol count dropping, or wMapNumber disagreeing with the tileset the disassembly assigns that map
