---
id: I019
kind: instrument
status: DISTRUSTED
created: 2026-08-12
distrusted_on: 2026-08-12
---

## Instrument

ffa --goto MAP:X,Y

## Validated by

Puts the machine in any of the 1100 rooms by GUEST-CALLING the ROM's own drawRoomFromMap (bank 01, B=map, C=(x<<4)|y), so what is read afterwards is the game's answer and not a reimplementation of it. Validated BOTH ways: it refuses when the warp does not take (the first run reported 'asked for map $09 (4,2), the game says map $00 (0,0)' because the state view was unbound, and it exited non-zero rather than dumping palettes for the wrong room), and on success six rooms across five maps reproduce their predicted DX palette block 32/32 EXACTLY, including three selector-0 rooms that settled issue #51. KNOWN LIMIT: it runs step 2 of the six-step loadMapInstantSequence, so loadMapInstantFinalSetup and LoadMapEnd never run — issue #53 is a palette mismatch on two maps that has NOT been excluded as an artefact of exactly this. The machine after a --goto is consistent for reading room state and is not a machine to keep playing.

## Known failure modes

(none recorded yet)

## DISTRUSTED 2026-08-12

For PALETTE questions only, and it is a by-construction lie rather than noise. `--goto` lands a room by guest-calling drawRoomFromMap, which does NOT reprogram CGB palette RAM, so the palette read afterwards is whatever was there before — and at boot that is block 0. Any derivation predicting block 0 therefore 'confirms' at 64/64 without the game having agreed to anything. That is precisely how issue #51 certified 109 rooms as white-on-black. It remains TRUSTED for landing a room and for reading room/tilemap state, which it verifies against wMapNumber/wRoomX/wRoomY. Use I020 (--goto-script) for anything palette-related: it runs the ROM's own six-step load to scriptOpCodeEND.

> Every result this instrument produced is suspect until it is re-validated.
