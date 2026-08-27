---
id: C060
kind: claim
status: holds
created: 2026-08-13
tags: render,sprites,voxels
depends: src/world/diorama_mesh.cpp#RoomMesh::walk_height_at, src/world/diorama_mesh.cpp#build_actor_sprite_batch, tests/world_tests.cpp
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:22
---

## Claim

Opted-in woven model surfaces place native actor billboard feet and shadows at the model's occupied-voxel height, while unmarked models and ordinary terrain remain at zero.

## Evidence

2026-08-13: tests/world_tests.cpp constructs the shipping RoomMesh path with an opted-in 2x2x2 model and verifies its sampled surface is 0.125 at its occupied centre and 0.0 on an unmarked model. It then passes an elevated mesh to the shipping build_sprite_batch path and verifies the resulting billboard base is 0.75 and its contact shadow 0.77 (surface plus the renderer's 0.02 separation). Full CTest (8 suites), ffa --selftest, and woven-model verification passed.

## What would falsify it

a live billboard or its contact shadow renders at a y different from `walk_height_at()` at the same WRAM entity-derived foot anchor, or a model without `surface=walk` raises that sampler

## Re-confirmed 2026-08-20

2026-08-20: shipping `build_sprite_batch` reads `RoomMesh::walk_height_at` at the character anchor. `world_tests.cpp` verifies 0.75 billboard feet, 0.77 shadow, 0.125 opted-in model surface and 0.0 unmarked surface; 11/11 CTest passes.

## Re-confirmed 2026-08-21

2026-08-21: full 13/13 CTest passed after the cliff placement correction; `world_tests` still exercises `build_sprite_batch` at the character anchor and verifies 0.75 billboard feet and 0.77 contact shadow.

## Re-confirmed 2026-08-22

2026-08-22: after 1f5e1fa, world_tests exercises build_actor_sprite_batch and verifies native actor feet at 0.75 and contact shadow at 0.77; full 21/21 CTest passed.

## Re-confirmed 2026-08-22

Re-verified after terrain projection changes: world tests pass in the final 24/24 suite and the strict headless room (7,5) render places 20 native sprite quads on the authored RoomMesh support.

## Re-confirmed 2026-08-22

Re-verified after correcting ActorSprite to the native centre/baseline convention: world_tests samples the opted-in surface at the corrected foot coordinate and still proves billboard y=0.75 and contact-shadow y=0.77. Full 24/24 CTest, selftest, and headless launcher render pass.

## Re-confirmed 2026-08-22

Post-commit re-verification: corrected centre/baseline world_tests still prove opted-in feet y=0.75 and shadow y=0.77; full 24/24 CTest passed.

## Re-confirmed 2026-08-25

world_tests still prove opted-in surface height 0.75, billboard feet 0.75 and contact shadow 0.77; the new assertion also proves SpriteBatch retains player_y=0.75. Full 25/25 Clang verifier passed.

## Re-confirmed 2026-08-27

Commit e6827ce passed world_tests and the full 25/25 verifier; opted-in woven walk surfaces still raise billboard feet/contact shadows while normal source-plane terrain remains zero.
