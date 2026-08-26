---
id: 84
title: Room (7,4) cliff backdrop is emitted as three support towers
status: resolved
symptom: FFA-textured room (7,4) still looks like tall isolated columns instead of the Game Boy cliff wall with three ledges
tags: terrain,ffa,geometry,cliff,facade,voxel,visual
created: 2026-08-27
updated: 2026-08-27
---

The FFA source picture shows one continuous stone cliff field with three grassy ledges and vine routes. Runtime closes every unpainted support edge to level zero, so the three ledges become six-, four-, and five-cell freestanding pillars. The exact room already authors only the visible front facade of each ledge; add explicit FFA-owned backdrop/closure semantics so this room emits the continuous pixel-art wall and short ledge lips, not generic support skirts. Vita remains reference-only.

### Resolution (2026-08-27)
Separated collision support from visual closure. Room (7,4) now renders 50 FFA-owned backdrop cells, three one-cell ledge lips, and zero generic support skirts; rooms (7,5)/(7,6) likewise give their authored facade strips room-local closure ownership. The focused production test reports 88/88 checks passed.

### Reopened (2026-08-27)
The user's runtime screenshot falsifies the resolution: the source-projected contour depth became giant occluding walls, disconnected platforms, and clear holes. Product geometry must preserve the connected FFA tilemap as one ground plane and render cliffs as shallow semantic voxel forms; tall contour supports/facades are analysis only.

### Resolution (2026-08-27)
Removed terrain-layout loading from the normal SceneAssets/RoomSceneLibrary path and removed launcher terrain generation. The connected product now keeps every FFA cell on one plane; room_patterns stands only the first cliff/vine row, reads the north-neighbour ROM room at seams, preserves deeper cliff/shadow source art, and never raises horizontal regions. Real default-launcher DX/Vulkan room (7,4) streamed 25/25 chunks with 3 shallow standing contours, no holes, and no tall walls; room (5,6) remained connected. The full verifier passed format, structure, every instrument selftest, 25/25 CTest, 16/16 application selftests, and clang-tidy.
