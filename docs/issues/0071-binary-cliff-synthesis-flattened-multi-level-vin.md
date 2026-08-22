---
id: 71
title: Binary cliff synthesis flattened multi-level vine rooms
status: resolved
symptom: Long climbable cliffs were collapsed into independent one-cell walls, flattening map $00 room (7,5) to one upper level.
tags: terrain,cliff,vine,projection,enhanced-world
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

`room_patterns` inferred one binary upper terrace per column and emitted every cliff-art cell as an independent upright. FFA map $00 room (7,5) contains several real elevations and long vine strips, so neither the height count nor the source-art ownership can be recovered from independent rows.

## Evidence

- FFA room grid contains vine metatile `$0b` in two long strips; its ROM attributes `$0d30` make it land-passable traversal art.
- Offline AoM room `M0000_07_05` has five wall traversal links connecting levels 0/3/4/5/6, and its collision sample independently shows support levels 0/1/3/4/5. AoM assets are not runtime inputs.
- The negative fixture reports elevation 1 under the former binary synthesis and 4 under the authored topology at western cell (0,0).

## Resolution

Added repo-native `TerrainLayout` chunks with support levels, grouped facade source rectangles, and climb projections. `00-07-05.terrain` contains four facades and five links. `RoomMesh::project_guest` supplies both actor feet and the player-camera anchor from the terrain layout copied into the built mesh. A headless Vulkan render of the exact room completed with 80/80 authored cells, 3804 colours, and no warnings.

This is the shipping direction for the enhanced world: hand-authored project data, with AoM used only
as an optional offline reference. Loading and playing require no AoM ROM, install, asset, parser, or
generated conversion.

## Remaining scope

This resolves the exact first chunk, not world coverage. Map $00 contains `$0b` in 17 rooms / 94 cells; each multi-level chunk must be authored and falsified rather than assigning a global height to `$0b`.
