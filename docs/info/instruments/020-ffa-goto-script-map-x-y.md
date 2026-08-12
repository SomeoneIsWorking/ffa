---
id: I020
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

ffa --goto-script MAP:X,Y

## Validated by

Warps by writing a script into the game's own WRAM buffer (wOpenChestScript3, $d633) — operands map/room/playerY/playerX then $00 = scriptOpCodeEND — setting wScriptCommand=$f4, the script pointer, wScriptBank=$0e and wMainGameState=$10, then running frames. The ENGINE dispatches all six steps of the load sequence in their natural context. This is the mechanism the game itself uses to warp when loading a save (loadSRAMCreateInitScript, 02:7a7f). Validated: it reproduces the six-room 32/32 palette result that the subroutine-calling warp produced, and it CAUGHT a false reading the partial warp hid — read before scriptOpCodeEND runs, map $09 (4,2) gives 4/32 instead of 32/32 because $f4 is the shutter variant and the palettes are mid-fade. It now waits for wMainGameState to leave $10 and errors out if the script never ends.

## Known failure modes

(none recorded yet)
