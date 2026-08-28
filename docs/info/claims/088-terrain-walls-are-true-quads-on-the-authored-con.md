---
id: C088
kind: claim
status: falsified
created: 2026-08-25
tags: hd2d
depends: src/world/terrain_wall_geometry.cpp
falsified_on: 2026-08-28
---

## Claim

Terrain walls are true quads on the authored contour edge: terrain_wall_geometry maps each facade/closure segment onto the polygon line (patch-split at 8x8 atlas-tile boundaries) at a fixed one-metatile-per-cell density, replacing the axis-aligned 1/4-cell voxel staircase; caps still select 1/4-cell voxel-top faces.

## Evidence

tests/room_patterns_tests.cpp: diagonal contour vertices all satisfy x==z with normal (-1,0,1); 1.25-cell repeating wall restarts the metatile at x=1.0 (u equal to x=0) while x=0.5 lands in a different sub-tile; 0.3-cell wall keeps its true extent off the voxel grid. Room (7,5) skirt vertices 5568->1236, facades 9360->936, room (7,6) skirts 288->72. ctest 25/25, check-extract 3 fixtures OK, headless renders scratch/screenshots/contour-after-{a,b}.png show straight diagonal terrace edges where contour-before showed staircase steps.

## What would falsify it

a headless render of a diagonal contour whose silhouette shows axis-aligned voxel steps, or a wall whose rock texture stretches when the edge length changes

## FALSIFIED 2026-08-28

terrain_wall_geometry now emits axis-aligned vertical faces per 1/16 path and height voxel; the former diagonal-plane test no longer describes the implementation

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
