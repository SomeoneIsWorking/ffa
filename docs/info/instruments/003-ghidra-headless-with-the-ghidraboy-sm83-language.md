---
id: I003
kind: instrument
status: trusted
created: 2026-08-06
---

## Instrument

Ghidra headless with the GhidraBoy SM83 language — decompiles bank-0 Game Boy code to C with the disassembly's symbol names applied

## Validated by

Cross-checked against a fact derived independently: getRoomMetaTilePointerYXinA (bank00:2546) decompiles to '&wRoomTiles + ((A >> 4) * 10 + (A & 0x0F))', which is exactly the row<<4|col packing already proven empirically by diffing three harvested template rooms. It also corrected a detail hand-reading got wrong (the override list terminates on $ff specifically, not on any bit-7 value). NOT validated for banked code: only bank 0 is imported, at its true addresses.

## Known failure modes

(none recorded yet)
