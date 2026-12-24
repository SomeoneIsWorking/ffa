---
id: 220
title: Boats stopped at the edge of the map, so the palm island could not be reached
status: fixed
symptom: FFA's sea goes round the world and the chocoboat with it. Here it ended at the edges of map $00, and the way to the island with Lich's cave leads over them.
tags: love,world,render,water,stage,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

Issue 0214 made the overworld round for walkers only. The water (`love/world/water.lua`) still ended at the last room.

## Fix

- `Water:word` reads the tiles round the world.
- `love/world/round_world.lua` draws the far side's sea and land beyond every edge, and at the corners.

Where a boat crosses the northern edge beside the island of 00(13,0) (picture x 130 to 132), the picture jumps by two tiles, because
the designed land there lies two tiles off (plan 0188).

## Test

`love/app/round_world_selftest.lua` sails over both edges and back. Found by the scripted player (plan 0192).
