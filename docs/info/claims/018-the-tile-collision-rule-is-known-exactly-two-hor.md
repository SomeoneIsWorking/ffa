---
id: C018
kind: claim
status: falsified
created: 2026-08-06
tags: collision
depends: third_party/FFA-Disassembly
falsified_on: 2026-08-11
---

## Claim

The tile-collision rule is known exactly: two horizontally adjacent tiles, ANDed, masked per movement mode.

## Evidence

checkObjectTileCollisions (bank00:18c0) reads verbatim: `inc D` (object y tile coord), then getRoomMetaTileAttributes at (D,E), then `inc E` and again at (D,E+1), then HLandDE to AND the two attribute words, then checkTileCollision. Its authored header says "A = object collision flags, D = object y tile coordinate, E = object x tile coordinate". So an object is two tiles wide and BOTH must satisfy its mode mask — land $30, water $c0, air $400.

## What would falsify it

a room where ANDing the two tile words disagrees with observed movement once the coordinate conversion is known

## FALSIFIED 2026-08-11

Overstated, and its own falsifier was written so it could never fire ('once the coordinate conversion is known' — a condition that gated it behind a different, unfinished step, which is why the 96.9%% fit was already evidence against it and nothing happened). The AND of the two horizontally adjacent words is correct and correctly read (bank00:18c0-18d4). 'Masked per movement mode' is NOT the whole rule: land (bank00:1983) and water (00:1957) are two-stage, and the second stage is a half-tile parity test on the coordinates (call_00_1a0b, 00:1a0b), while (attr & $30)==0 takes a getDoorStatus path rather than blocking. Superseded by C025.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
