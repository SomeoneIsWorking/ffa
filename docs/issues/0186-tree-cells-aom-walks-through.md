---
id: 186
title: Voxel trees stand on cells AoM marks walkable, so actors walk through them
status: open
symptom: Topple's border conifers (0E $1c, 136 of 137 cells walkable) and map $00's conifers ($37, 147 of 201) stand on AoM ground; the player can walk into a 3D tree.
tags: love,world,render,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Reproduction

`luajit` over every authored map: count cells whose metatile's kind is `tree`
(data/diorama/metatiles) against `cell.walkable`. Walk west along Topple's 0E(0,0) column 0.

## Cause

The trees are FFA's pictures (love/render/metatile_models.lua); the ground is AoM's collision (G001).
AoM's Topple and overworld have ground where FFA drew its tree border.

## Open

Either the models give way (no model on AoM ground) or they block (prop collision over AoM ground,
which G001 forbids without evidence). Needs a ruling on which authority a tree's footprint follows.
