---
id: 28
title: Read the mechanism backwards: the & 7 is on the OBJECT byte, not the tile
status: resolved
symptom: Concluded "metatile byte 5 & 7 is a terrain type, 4 = solid, 5 = walkable" — the correlation was real but the mechanism was inverted
tags: collision,re,correction
created: 2026-08-06
updated: 2026-08-06
---

checkTileCollision (bank00:190f) carries an authored header comment saying plainly:

    ; A = object collision flags
    ; D = y tile coordinate, E = x tile coordinate
    ; HL = tile attributes

So `and A,$07` masks the OBJECT byte, selecting a movement mode, and HLandDE masks the TILE word. I read the decompiled C, saw `param_1 & 7` branching, and assumed param_1 was the tile attribute because that was what I was looking for.

Correct model: object collision byte & 7 = mode (.land 1, .air 3, .water 5 — the disassembly own labels). Each mode masks the tile word (attr_a | attr_b<<8): land $30, water $c0, air $400, mode 4 $200, mode 2 $100. **Land passability is attr_a & $30** — a different byte from the one I had claimed.

Two things would have caught it sooner:
- The header comment was right there in the .asm. I went to Ghidra without reading the surrounding source first.
- The player collision byte $c9 & 7 = 1 lines up exactly with the .land branch. That confirmation was available from data already in hand.

The empirical evidence I had (attr_b & 7 separating border from interior) was genuine, which is what made the wrong model convincing. A correlation that holds is not a mechanism.
