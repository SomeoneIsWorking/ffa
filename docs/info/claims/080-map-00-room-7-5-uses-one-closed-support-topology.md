---
id: C080
kind: claim
status: falsified
created: 2026-08-22
tags: terrain,rendering
depends: src/world/terrain_layout.cpp#TerrainSupport::contains, src/world/terrain_support_geometry.cpp#append_terrain_support_cap, src/world/terrain_support_geometry.cpp#append_terrain_support_skirts, src/world/room_scene_geometry.cpp#apply_manual_levels, src/world/terrain_facade_geometry.cpp#append_terrain_facades, tests/room_patterns_tests.cpp
reconfirmed: 2026-08-22
verified_at: 2026-08-22 17:57:06
falsified_on: 2026-08-22
---

## Claim

Map $00 room (7,5) uses one closed support topology for its elevated cap silhouettes, walk heights, and facade top edges.

## Evidence

room_patterns_tests requires four support areas totalling 29 cell^2, probes inside/outside the level-3 V notch and the highest shared runtime walk edge, checks flipped cap UV/palette/shade, verifies 14 support-derived facade segments, and checks five closure skirts at their exact endpoints, heights, and normals. support-contours-closed-perspective.png and support-contours-closed-topdown.png were rendered headlessly from native-dx.state without the former square overhang, open wall, or clear-colour hole.

## What would falsify it

A cap triangle projects outside its named support, emitted cap area differs from 29 cell^2, walk height is raised in the tested V notch, a facade top vertex differs from the named support arc, an exposed non-seam edge lacks a skirt to its adjacent level, or an exact-room render shows a square cap/open wall/void at a contour.

## Re-confirmed 2026-08-22

Final verification: room_patterns_tests passed 54/54 including support area, V-notch walk queries, exact shared-edge runtime height, flipped UV/palette/shade, five skirt endpoints/heights/normals, clockwise rejection, and out-of-range edge rejection; all 24 CTest gates passed; headless perspective/top-down Vulkan renders completed without terrain-support closure errors.

## FALSIFIED 2026-08-22

The support-open audit found three exposed non-seam diagonals in room (7,5): upper-west edges 5/9 and upper-east edge 7. Its stated no-unowned-edge falsifier was met.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
