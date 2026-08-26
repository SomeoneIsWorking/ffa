---
id: C086
kind: claim
status: falsified
created: 2026-08-25
tags: terrain,rendering,texture
depends: src/world/terrain_voxel_wall.cpp#append_repeating_terrain_voxel_wall, src/world/terrain_support_geometry.cpp#append_terrain_support_skirts, tests/room_patterns_tests.cpp
reconfirmed: 2026-08-25
verified_at: 2026-08-25 00:58:09
falsified_on: 2026-08-26
---

## Claim

Generic terrain closure walls preserve the live cliff metatile scale independently of edge length without changing the 1/4-cell voxel geometry.

## Evidence

append_repeating_terrain_voxel_wall advances source art by four pixels per terrain voxel, repeats enough CellArt entries to cover the quantized X/Z and Y spans, and clips only the fractional tail. The shipping support-skirt path calls it while authored facade strips retain append_terrain_voxel_wall. The focused 1.25-by-1.25-cell test proves the first cell UVs repeat at the tail and reports a 2x2 source grid; room_patterns passes 70/70, the complete verifier passes 25/25 plus selftests and clang-tidy, and an offscreen Vulkan render of map $00 room (5,6) shows native-scale cliff pixels on unchanged large boxes.

## What would falsify it

A generic closure edge maps fewer or more than one 16-pixel cliff metatile per world cell, its UVs fail to repeat after one cell, or the repeating-art path changes support outlines, elevations, or the 1/4-cell geometry.

## Re-confirmed 2026-08-25

The final regression covers both a 1.25-cell front edge and a 1.25-cell return edge at 1.25-cell height: both allocate a 2x2 repeated source grid, emit the same 25 coarse faces, and repeat the first cell UVs at the fractional tail. room_patterns passes 70/70. The earlier complete verifier passed all 25 CTests, application selftests, format, structure, and clang-tidy; the offscreen Vulkan map $00 room (5,6) render retains the same boxes with native-scale wall art.

## Re-confirmed 2026-08-25

room_patterns retains all 70 texture-repeat and coarse-geometry checks, including the 2x2 repeated source grids and 25 coarse faces, after the unrelated player-anchor assertion; full 25/25 Clang verifier passed.

## FALSIFIED 2026-08-26

The mechanism no longer exists: commit bf40914 deliberately replaced axis-aligned 1/4-cell terrain_voxel_wall staircases with terrain_wall_geometry true contour quads (C088). Repeating one 16-pixel metatile per world cell remains true, but the claim's assertion that the voxel geometry is unchanged and its append_repeating_terrain_voxel_wall dependency are false. C088 and issue #77 carry the current wall contract.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
