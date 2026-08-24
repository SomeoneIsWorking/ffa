---
id: C083
kind: claim
status: holds
created: 2026-08-24
tags: terrain,rendering
depends: src/world/terrain_map_topology.cpp#TerrainMapTopology::validate_seams, src/world/terrain_polygon.cpp#clip_terrain_polygon_to_rectangle, data/diorama/terrain/00-map.terrain, tests/room_patterns_tests.cpp
reconfirmed: 2026-08-24
verified_at: 2026-08-24 21:56:05
---

## Claim

Map-space terrain contours are clipped into room render views without becoming separate room-owned cliffs.

## Evidence

Map 00 owns five collision-derived support loops in 00-map.terrain. room_patterns_tests passes 65/65 and verifies conserved global areas across 2/4/2 room views plus paired reversed open seam edges; TerrainLayoutLibrary rejects any unmatched open seam. The same gate proves source tiers use one quarter-cell conversion for support, facade, climb, walk, and actor heights. The live Vulkan render from native-dx.state shows the former right-side clear-colour slit replaced by one continuous, calibrated terrace, while the actor/atlas/palette oracles remain exact.

## What would falsify it

Any room file can own a support, any derived open edge lacks an equal reversed neighbor at the same level, the clipped component areas cease to sum to 29/9.5/14.5 cell squared, or either reproduction render regains the interior slit.

## Re-confirmed 2026-08-24

Re-proved after vertical calibration: 65/65 room-pattern checks conserve the 29/9.5/14.5-cell-squared map contours and reversed seam pairs while one parser-boundary conversion aligns supports, facades, climbs, walk heights, and actors. The live native-dx.state Vulkan frame keeps the connected eastern terrace without the former multi-cell tower silhouette.
