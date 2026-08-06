---
id: C021
kind: claim
status: holds
created: 2026-08-07
tags: render,collision
depends: src/world/rom_data.h, src/world/diorama_mesh.cpp
---

## Claim

A blocked metatile's HEIGHT CLASS is in the ROM: the air mask separates low obstacles from tall ones.

## Evidence

Of 1864 metatiles across all 16 maps, 984 block land; 565 of those allow air and 475 do not, so the ROM does draw the distinction. Checked against two rooms harvested from the running game: map $03 room (0,0) — every cell of the outer wall ring blocks air, while the bed ($1d), table ($0f), pots ($1a), counter ($16) and chairs all allow it; map $0d room (0,5) — the wall blocks air, the rocks ($2c) allow it. The renderer now draws two levels instead of one, which is why furniture no longer stands as tall as the wall behind it.

## What would falsify it

if a room is found where a metatile that blocks land but allows air is visibly a wall, tree or cliff, or one that blocks air is visibly furniture, a rock or a bush — the flag is about flight, and its use as a visual height is an interpretation of it
