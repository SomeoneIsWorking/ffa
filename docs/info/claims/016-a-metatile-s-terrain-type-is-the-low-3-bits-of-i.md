---
id: C016
kind: claim
status: holds
created: 2026-08-06
tags: collision,metatiles
depends: third_party/FFA-Disassembly
---

## Claim

A metatile's terrain type is the low 3 bits of its SIXTH byte, and type 5 is walkable floor while type 4 is solid.

## Evidence

From the code: getRoomMetaTileAttributes (bank00:16af) decompiles to *(u16*)(table + index*6 + 4) — confirming the 6-byte stride and that bytes 4-5 are the attributes. checkObjectTileCollisions (bank00:18c0) tests that word & 0x700 and passes its HIGH byte to checkTileCollision (bank00:190f), which does `& 7` and branches per value, each type mapping to different collision bits (0x400, 0x200, 0x100, 0xc0, 0x30). From the data: in map $01 room (4,7), a brick room whose appearance is known, type 4 forms the complete border and type 5 the open interior; the same holds in outdoor map $00 where trees are type 4 and the walkable clearing type 5.

## What would falsify it

a room whose type-4 cells do not correspond to its solid areas, or an entity standing on a type-4 cell once the collision origin is known
