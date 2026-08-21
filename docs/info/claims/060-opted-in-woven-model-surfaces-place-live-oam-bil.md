---
id: C060
kind: claim
status: holds
created: 2026-08-13
tags: render,sprites,voxels
depends: src/world/diorama_mesh.cpp#RoomMesh::walk_height_at, src/world/diorama_mesh.cpp#build_sprite_batch, tests/world_tests.cpp
reconfirmed: 2026-08-21
verified_at: 2026-08-21 12:15:26
---

## Claim

Opted-in woven model surfaces place OAM billboard feet and shadows at the model's occupied-voxel height, while unmarked models and ordinary terrain remain at zero.

## Evidence

2026-08-13: tests/world_tests.cpp constructs the shipping RoomMesh path with an opted-in 2x2x2 model and verifies its sampled surface is 0.125 at its occupied centre and 0.0 on an unmarked model. It then passes an elevated mesh to the shipping build_sprite_batch path and verifies the resulting billboard base is 0.75 and its contact shadow 0.77 (surface plus the renderer's 0.02 separation). Full CTest (8 suites), ffa --selftest, and woven-model verification passed.

## What would falsify it

a live OAM billboard or its contact shadow renders at a y different from walk_height_at() at the same OAM-derived foot anchor, or a model without surface=walk raises that sampler

## Re-confirmed 2026-08-20

2026-08-20: shipping build_sprite_batch still reads RoomMesh::walk_height_at at the OAM-derived anchor. tests/world_tests.cpp verifies 0.75 billboard feet, 0.77 shadow, 0.125 opted-in model surface and 0.0 unmarked surface; 11/11 CTest passes.

## Re-confirmed 2026-08-21

2026-08-21: full 13/13 CTest passed after the cliff placement correction; world_tests still exercises build_sprite_batch at the OAM-derived anchor and verifies 0.75 billboard feet and 0.77 contact shadow.
