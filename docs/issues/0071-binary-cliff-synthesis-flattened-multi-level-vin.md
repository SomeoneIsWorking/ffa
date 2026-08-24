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

`room_patterns` inferred one binary upper terrace per column and emitted every cliff-art cell as an independent upright. FFA map $00 room (7,5) contains several real elevations, long vine strips, and concave plan-view boundaries, so neither height nor source-art ownership can be recovered from independent rows. The first exact-room replacement improved facade paths but left `push_ground` emitting complete rectangular cells: wall tops and horizontal caps had different topology, producing overhangs and erasing the source V contour.

## Evidence

- FFA room grid contains vine metatile `$0b` in two long strips; its ROM attributes `$0d30` make it land-passable traversal art.
- Offline AoM room `M0000_07_05` has five wall traversal links connecting levels 0/3/4/5/6, and its collision sample independently shows support levels 0/1/3/4/5. AoM assets are not runtime inputs.
- Offline AoM horizontal collision triangles normalize directly to the FFA room's 10x8 cell space and union into four elevated closed supports with areas 8/6/13/2 cell². The level-3 western boundary contains the source's vertical, diagonal-in, diagonal-out, horizontal V.
- The negative fixture reports elevation 1 under the former binary synthesis but level 0 outside the authored western contour and calibrated world height 1 inside source tier 4.
- The room-pattern fixture requires five facade arcs, 14 segments, 39 source cells / 936 facade vertices consumed once, seven diagonal segments, exactly 29 cell² of emitted cap area, and 13 true-end closure skirts / 384 vertices at the calibrated adjacent heights. It also probes both sides of the tier-3 notch, the highest shared walk edge, and the tier-3 contour's matching continuation in room `(8,5)`.

## Resolution

Added validated named `TerrainSupport` polygons and made them the shared authority. `terrain_support_geometry` ear-clips each concave outline, clips every triangle against the original metatile quadrants, and derives UVs/AO without stretching the art. `apply_manual_levels` queries the same inclusive polygons and chooses the highest shared boundary. `facade-support` derives wall paths from named support vertices, condensing only collinear runs, so the four-column source strip paints the full six-edge V without cutting its turn. Unpainted contour boundaries get source-art skirts to their exact adjacent levels. The level-zero picture continues beneath elevated layers rather than exposing clear colour outside a notch. `00-map.terrain` owns each full support in map space; `00-07-05.terrain` contains five facade arcs and five climb links for its clipped views. The loader derives room seams and validates their reversed neighbor edges. Headless perspective and top-down Vulkan captures show the connected angled contours without the former square caps or voids.

This is the shipping direction for the enhanced world: hand-authored project data, with AoM used only
as an optional offline reference. Loading and playing require no AoM ROM, install, asset, parser, or
generated conversion.

## Remaining scope

This resolves the exact first chunk, not world coverage. Map $00 contains `$0b` in 17 rooms / 94 cells; each multi-level chunk must be authored and falsified rather than assigning a global height to `$0b`.
