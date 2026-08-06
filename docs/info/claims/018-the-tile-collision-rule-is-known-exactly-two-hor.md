---
id: C018
kind: claim
status: holds
created: 2026-08-06
tags: collision
depends: third_party/FFA-Disassembly
---

## Claim

The tile-collision rule is known exactly: two horizontally adjacent tiles, ANDed, masked per movement mode.

## Evidence

checkObjectTileCollisions (bank00:18c0) reads verbatim: `inc D` (object y tile coord), then getRoomMetaTileAttributes at (D,E), then `inc E` and again at (D,E+1), then HLandDE to AND the two attribute words, then checkTileCollision. Its authored header says "A = object collision flags, D = object y tile coordinate, E = object x tile coordinate". So an object is two tiles wide and BOTH must satisfy its mode mask — land $30, water $c0, air $400.

## What would falsify it

a room where ANDing the two tile words disagrees with observed movement once the coordinate conversion is known
