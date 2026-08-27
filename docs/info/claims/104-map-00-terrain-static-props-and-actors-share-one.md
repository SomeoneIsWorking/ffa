---
id: C104
kind: claim
status: holds
created: 2026-08-28
tags: terrain,projection,aom,actors
depends: src/world/cliff_embedding.cpp#CliffEmbedding::build, src/world/terrain_support_geometry.cpp#append_cell_surface, src/world/actor_terrain.cpp#RoomMesh::project_guest
reconfirmed: 2026-08-28
verified_at: 2026-08-28 01:36:53
---

## Claim

Map-00 terrain, static props, and actors share one inverse FFA elevation projection, with every projected profile disagreement closed once across room seams.

## Evidence

The supported ROM reports 15 components, 14 AoM-calibrated elevated plateaus, 293 directly profiled cliff cells, and 319 owned projected seam closures. room_patterns_tests proves a one-level source ribbon becomes a vertical face, a torn edge emits closure geometry, models follow projected Z, and project_guest maps upper/cliff feet to the same world points. Real DX/Vulkan renders of rooms (7,4), (7,5), and (3,3) streamed 25/25 chunks without the former black profile gaps.

## What would falsify it

Any streamed room boundary reopens a clear crack, a source-projected cap is not horizontal, a directly owned cliff remains a long walkable ramp, or an actor/static prop resolves to a different world point than its terrain surface.

## Re-confirmed 2026-08-28

Commit 749f22d passed scripts/verify.py completely: format, structure, every Python instrument selftest, 29/29 CTest including exact actor projection and torn-seam controls, 16/16 app selftests, and all configured clang-tidy units. Real Vulkan rooms (7,4), (7,5), and (3,3) streamed 25/25 chunks; the zero-argument launcher reached SDL/Vulkan enhanced gameplay and reported 319 projected seam closures.
