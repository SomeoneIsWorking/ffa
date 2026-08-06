---
id: C017
kind: claim
status: holds
created: 2026-08-06
tags: collision,metatiles
depends: third_party/FFA-Disassembly
---

## Claim

Tile passability is per movement mode: the object byte picks the mode, the tile attribute word answers it.

## Evidence

checkTileCollision (bank00:190f) header comment states "A = object collision flags, HL = tile attributes"; it does `and A,$07` and branches to authored labels .land (mode 1), .air (mode 3), .water (mode 5), each calling HLandDE (bank00:29b2, an AND) with a mask against the TILE word: land $30, water $c0, air $400, mode 4 $200, mode 2 $100. The word is attr_a | attr_b<<8, so land/water test attr_a and the rest test attr_b. Confirmed: the player collision byte $c9 & 7 = 1 = LAND, and enemies $91 & 7 = 1 too. Rendering attr_a & $30 over map $01 room (4,7) produces a walkable interior with a solid border and an alternating doorway row, matching the room.

## What would falsify it

an object whose collision byte & 7 is not a mode the branch table handles, or a room whose attr_a & $30 map contradicts where land objects can stand once the collision origin is known
