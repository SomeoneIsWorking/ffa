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

### Reopened (2026-08-27)
The user's new runtime observation falsifies the source-plane resolution: preserving cliff art and standing only contour-start cards leaves the cliff caps flat. Product geometry needs bounded shallow raised terraces with base ground underneath, not a fully flat plane and not the rejected 4-11-cell projected-depth field.

### Note (2026-08-27)
Dead end: extending surface ownership to every diagonal seed recognized by the ordering graph increased profiled cells from 293 to 382, but the real Vulkan (7,4) capture immediately produced tall side slabs and a clear rectangular hole. A diagonal adjacency can constrain which plateau is higher without proving that the entire source column belongs to that facade. The change and its test were removed.

### Resolution (2026-08-27)
Root cause: both prior fixes conflated pictured cliff depth with elevation—first as repeated support height, then by flattening every cap. The product now solves one whole-map upper/lower partial order, assigns minimal ordinal ranks, and stretches only directly owned complete source columns once between their endpoint ranks. Real Vulkan map $00 room (7,4) reports 22 profiled cells, preserves the FFA footprint, and shows no repeated cards, support towers, or clear holes. The full 26-test verifier and clang-tidy pass. Automatic AoM grading remains separate issue 86.
