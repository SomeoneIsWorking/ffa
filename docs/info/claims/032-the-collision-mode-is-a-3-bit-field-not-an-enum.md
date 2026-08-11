---
id: C032
kind: claim
status: holds
created: 2026-08-12
tags: collision,re
depends: src/world/collision.h, src/world/collision.cpp
---

## Claim

The collision mode is a 3-bit FIELD, not an enum: bit 0 'blocked by walls', bit 1 flies (inferred), bit 2 'walk on water' — which accounts for all eight dispatch branches at $1911-$1929.

## Evidence

Bits 0 and 2 are named by the disassembly's own memory map (src/memory.asm, object struct offset $02, 'Collision flags'). Bit 1 is inferred: mode 3 is bit0|bit1 and the ROM labels that branch '.air' with mask $400. The eight branches then read as 0=passes everything, 1=land, 2=$100, 3=air/$400, 4=$200, 5=water, 6 and 7 blocked — matching the transcription in src/world/collision.cpp branch for branch.

## What would falsify it

MEASUREMENT, WHICH HAS NOT BEEN DONE. Two independent samples produce only modes 0 and 1 (fixtures: 494 calls, 152 mode-0 and 342 mode-1; 200k dx.state run: 1163 calls all mode 1), so six branches including water have NO real-play evidence and this claim rests on reading alone. Falsified if an object with bit 1 set fails to cross a cell whose attribute has $400 but not $30, or if one with bit 2 set does not behave as .water over a $c0 cell.
