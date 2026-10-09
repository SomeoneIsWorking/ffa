---
id: 186
title: Voxel trees stand on cells AoM marks walkable, so actors walk through them
status: resolved
symptom: Topple's border conifers (0E $1c, 136 of 137 cells walkable) and map $00's conifers ($37, 147 of 201) stand on AoM ground; the player can walk into a 3D tree.
tags: love,world,render,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Reproduction

`luajit` over every authored map: count cells whose picture was a tree metatile against
`cell.walkable`. Walk west along Topple's 0E(0,0) column 0.

## Cause

The trees were FFA's pictures stood up as models; the ground is AoM's collision (G001).
AoM's Topple and overworld have ground where FFA drew its tree border.

## Resolution

Trees follow AoM: a voxel tree stands only on a cell whose AoM top is a tree mesh
(love/render/surface_models.lua over `top-row`), and the FFA-picture models are gone. No authored
room has an AoM tree on walkable ground. Check: count `top == "tree"` cells against
`cell.walkable` over every authored map (0 and 0).
