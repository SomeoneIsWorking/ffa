---
id: 214
title: The overworld ended at its edges, so the Bone Key's cave could not be reached
status: fixed
symptom: From the southern beach at 00(13,15) nothing led on. The island with the cave of Iflyte at 00(15,0) and the north-western shore were cut off from the rest of the world.
tags: love,world,render,stage,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

FFA counts its rooms in two nibbles, so its overworld is round. Its story needs that twice: from the beach (13,15) one walks down
into (13,0), and from the island's eastern end (15,1) into (0,1), along the shore to (0,0) and back in at (15,0), where the
Bone Key opens the cave. The designed map took all four openings for the edge of the world and put invented rock behind them.

## Fix

- `love/world/round_world.lua`: the ground goes on over the edges (`Terrain`, `Simulation`), and the land beyond is drawn a second
  time there. These are the only places of map $00 where both sides are open: picture x 134-138, and rows 2, 3, 11 and 12.
- The beach and the island's eastern end rise in half steps, so that the land meets at one height. The invented rock is gone.
- A room entered over an edge is entered by the right side (`Door.entered_through`).

## Test

`love/app/round_world_selftest.lua`. Found by the scripted player (plan 0192), which walks it.
