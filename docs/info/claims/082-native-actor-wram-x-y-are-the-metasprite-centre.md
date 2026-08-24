---
id: C082
kind: claim
status: holds
created: 2026-08-22
tags: sprites,terrain
depends: src/world/actor_terrain.cpp#actor_is_on_vine, src/world/diorama_mesh.cpp#build_actor_sprite_batch
reconfirmed: 2026-08-24
verified_at: 2026-08-24 21:56:05
---

## Claim

Native actor WRAM x/y are the metasprite centre/baseline, and only the native vine-attribute predicate permits climb projection.

## Evidence

Slot 8 WRAM and both OAM pieces carry y=49 while visible pixels occupy 33..48. The corrected headless render resolves it to `(7.50, 0.75, 3.0625)` on the calibrated tier-3 support and shows the complete enemy; room_patterns_tests distinguishes a $0800-positive climber from this negative actor.

## What would falsify it

Any native actor OAM oracle shows a different semantic baseline, a $0800-negative actor enters project_climb, or the slot-8 regression no longer resolves to y=0.75,z=3.0625.

## Re-confirmed 2026-08-24

Re-proved after terrain tier calibration: room_patterns_tests resolves the -negative slot-8 baseline to y=0.75,z=3.0625 on source tier 3, while a vine-positive actor alone consumes the calibrated climb projection; 65/65 checks pass.
