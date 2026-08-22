---
id: C079
kind: claim
status: falsified
created: 2026-08-22
tags: terrain,rendering
depends: src/world/terrain_facade_geometry.cpp#append_terrain_facades, src/world/terrain_layout.cpp#finish_facade
falsified_on: 2026-08-22
---

## Claim

Map $00 room (7,5) preserves the source image eastern cliff turns as two non-axis-aligned facade segments, with each source-art column consumed by exactly one contour segment.

## Evidence

`tests/room_patterns_tests.cpp` requires 4 facades / 9 segments / 39 source cells / 936 emitted vertices / 2 diagonal segments. Reproduction command `./build-clang/ffa --dx --load-state scratch/saves/native-dx.state --frames 1 --check-native-actors --diorama scratch/screenshots/angled-corners-grid-native-world.png` passed native actor 5/5, OBJ atlas 3168/3168, and OBJ palette 64/64; its gitignored capture visibly shows both bevels.

## What would falsify it

A room (7,5) mesh reports anything other than two diagonal facade segments, a source column is omitted/duplicated, or the exact-room render shows the eastern faces flattened into straight rectangular walls.

## FALSIFIED 2026-08-22

The user-provided close-up shows the source cliff boundary has a concave staircase contour, while the rendered elevated support remains a full rectangular ground quad with a square edge. The test proved facade segments only, not the combined face-plus-cap silhouette.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
