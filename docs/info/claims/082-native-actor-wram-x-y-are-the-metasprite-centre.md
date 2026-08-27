---
id: C082
kind: claim
status: holds
created: 2026-08-22
tags: sprites,terrain
depends: src/world/actor_terrain.cpp#actor_is_on_vine, src/world/diorama_mesh.cpp#build_actor_sprite_batch
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:22
---

## Claim

Native actor WRAM x/y are the metasprite centre/baseline, and only the native vine-attribute predicate permits climb projection.

## Evidence

Slot 8 WRAM and both OAM pieces carry y=49 while visible pixels occupy 33..48. The corrected headless render resolves it to `(7.50, 3.0, 3.0625)` on the level-3 support and shows the complete enemy; room_patterns_tests distinguishes a $0800-positive climber from this negative actor.

## What would falsify it

Any native actor OAM oracle shows a different semantic baseline, a $0800-negative actor enters project_climb, or the slot-8 regression no longer resolves to y=3,z=3.0625.

## Re-confirmed 2026-08-24

Re-proved with voxel contour surfaces and unchanged authored heights: room_patterns_tests resolves the $0800-negative slot-8 baseline to y=3,z=3.0625 on level 3, while a vine-positive actor alone consumes climb projection; 65/65 checks pass.

## Re-confirmed 2026-08-24

The restored authored levels keep the real slot-8 actor baseline at y=3 and climbing projection at y=2; room_patterns_tests passes all 65 checks after coarse textured voxel emission.

## Re-confirmed 2026-08-25

room_patterns still proves the real vine-negative slot-8 actor resolves to level 3 and the vine-positive actor to level 2; its SpriteBatch now also retains the projected player Y. Full 25/25 Clang verifier passed.

## Re-confirmed 2026-08-27

Commit e6827ce passed actor-terrain and room-pattern regressions in the complete verifier. WRAM centre/baseline mapping and the -only vine predicate remain unchanged; normal product terrain now stays on the source plane.
