---
id: I019
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

ffa --goto MAP:X,Y

## Validated by

Puts the machine in any of the 1100 rooms by GUEST-CALLING the ROM's own drawRoomFromMap (bank 01, B=map, C=(x<<4)|y), so what is read afterwards is the game's answer and not a reimplementation of it. Validated BOTH ways: it refuses when the warp does not take (the first run reported 'asked for map $09 (4,2), the game says map $00 (0,0)' because the state view was unbound, and it exited non-zero rather than dumping palettes for the wrong room), and on success six rooms across five maps reproduce their predicted DX palette block 32/32 EXACTLY, including three selector-0 rooms that settled issue #51. KNOWN LIMIT: it runs step 2 of the six-step loadMapInstantSequence, so loadMapInstantFinalSetup and LoadMapEnd never run — issue #53 is a palette mismatch on two maps that has NOT been excluded as an artefact of exactly this. The machine after a --goto is consistent for reading room state and is not a machine to keep playing.

## Known failure modes

(none recorded yet)
