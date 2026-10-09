---
id: 180
title: NPC spawn table tiles were read Y before X
status: resolved
symptom: Every fixed-position NPC spawned at its tile mirrored across the diagonal; Topple's salesmen stood by the shop door instead of behind the counter.
tags: love,npc,spawn,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Reproduction

Enter 02(0,0) from Topple's house at 0E(1,0) and read the salesmen's source positions: the LÖVE
session put NPC_INV_SALESMAN_1 at (56,120); the guest's spawn row 84 column 1 (`data_03_7a7a`,
`$0d, $06`) places it at object (112,64).

## Cause

`love/assets/npc_spawn.lua:decode` read each location pair as `y, x`. spawnNpcsFromTable 03:4533 loads
the first byte into E and the second into D, and createObject 00:0AAE makes D the Y tile (+2, x8) and
E the X tile (+1, x8). The decoded "Y" reached 18 while the room has 16 tile rows, the tell.

## Resolution

The pair is read `x, y`.

## Tests

- `love/game/room_npc_selftest.lua` writes the fixture pair in the guest's order (X 5, Y 4).
- `love/app/shop_talk_selftest.lua` walks to (112,80) and talks to the salesman directly north of it.

Some spawn columns still name tiles a room cannot hold (rows 5, 88, 92, 93 with Y 14; rows 7, 22 with a
`$FF` byte; rows 97, 104 with X `$FE`); none is in an authored room.
