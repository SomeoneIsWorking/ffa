---
id: C083
kind: claim
status: holds
created: 2026-08-24
tags: terrain,rendering
depends: src/world/terrain_map_topology.cpp#TerrainMapTopology::validate_seams, src/world/terrain_polygon.cpp#clip_terrain_polygon_to_rectangle, data/diorama/terrain/00-map.terrain, tests/room_patterns_tests.cpp
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:21
---

## Claim

Map-space terrain contours are clipped into room render views without becoming separate room-owned cliffs.

## Evidence

Map 00 owns five collision-derived support loops in 00-map.terrain. room_patterns_tests passes 65/65 and verifies conserved global areas across 2/4/2 room views plus paired reversed open seam edges; TerrainLayoutLibrary rejects any unmatched open seam. Caps, facades, and true-end closures are coarse 1/4-cell voxel surfaces while the authored levels remain 1/3/4/5. An offscreen Vulkan render from native-dx.state shows continuous voxel contours across room seams, while the actor/atlas/palette oracles remain exact.

## What would falsify it

Any room file can own a support, any derived open edge lacks an equal reversed neighbor at the same level, the clipped component areas cease to sum to 29/9.5/14.5 cell squared, or a reproduction render regains the interior slit.

## Re-confirmed 2026-08-24

Re-proved after coarse-voxel surface conversion: 65/65 room-pattern checks conserve the 29/9.5/14.5-cell-squared map contours and reversed seam pairs. A direct diagonal fixture proves 32 axis-aligned voxel faces on the 1/4 grid; an offscreen native-dx.state render keeps the authored heights and connected eastern terrace.

## Re-confirmed 2026-08-24

All 65 contour checks conserve the 29/9.5/14.5-cell-squared map contours and reversed seam pairs. The direct fixture proves 32 axis-aligned 1/4-cell voxel faces with nonconstant UVs inside each face; the offscreen native-dx.state Vulkan capture preserves the full cliff texture, authored heights, and connected eastern terrace. The complete headless verifier passes 24/24 tests plus selftests and clang-tidy.

## Re-confirmed 2026-08-25

After the closure UV correction, room_patterns passes 70/70 including conserved map-space contours,
reversed room seams, the coarse diagonal wall fixture, and native-scale fractional front/return
closures. The complete verifier passes all 25 CTests plus application selftests and clang-tidy; an
offscreen Vulkan render of map $00 room (5,6) keeps the continuous map-owned boxes.

## Re-confirmed 2026-08-27

Commit e6827ce keeps TerrainLayout as an explicit diagnostic. room_patterns_tests passed in the full verifier and still proves map-space clipping, conserved areas, and reversed seam validation even though SceneAssets no longer loads the hypothesis.
