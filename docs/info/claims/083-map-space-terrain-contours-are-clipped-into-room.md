---
id: C083
kind: claim
status: holds
created: 2026-08-24
tags: terrain,rendering
depends: src/world/terrain_map_topology.cpp#TerrainMapTopology::validate_seams, src/world/terrain_polygon.cpp#clip_terrain_polygon_to_rectangle, data/diorama/terrain/00-map.terrain, tests/room_patterns_tests.cpp
---

## Claim

Map-space terrain contours are clipped into room render views without becoming separate room-owned cliffs.

## Evidence

Map 00 now owns five collision-derived support loops in 00-map.terrain. room_patterns_tests passes 64/64 and verifies conserved global areas across 2/4/2 room views plus paired reversed open seam edges; TerrainLayoutLibrary rejects any unmatched open seam. Default and yaw-45 Vulkan renders from native-dx.state show the former right-side clear-colour slit replaced by one continuous terrace, while the actor/atlas/palette oracles remain exact.

## What would falsify it

Any room file can own a support, any derived open edge lacks an equal reversed neighbor at the same level, the clipped component areas cease to sum to 29/9.5/14.5 cell squared, or either reproduction render regains the interior slit.
