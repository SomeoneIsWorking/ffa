---
id: C074
kind: claim
status: holds
created: 2026-08-22
tags: render,sprites,re
depends: src/app/native_actors.cpp#NativeActorState::observe_call, src/app/live_scene.cpp#build_live_scene, src/world/diorama_mesh.cpp#build_actor_sprite_batch
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:42:00
---

## Claim

The shipping HD-2D actor path preserves semantic object ownership without reading OAM.

## Evidence

NativeActorState observes setMetaspriteForObject before shadow OAM emission, stages the semantic
writes, and commits them at the shared post-VBlank `$0074` boundary. `build_actor_sprite_batch`
emits exactly one billboard per object. The 2936-step enhanced crossing replay compared 5/5 exact
presented actors with 0 differences; active attack frame 55 compared 3/3 with 0 differences;
world_tests fixes the two-touching-actor case at 2 actors and 8 quads and retains a stable semantic
player anchor when attack fragments extend the picture.

## What would falsify it

Any shipping `build_live_scene` call reads OAM, `build_actor_sprite_batch` merges two ActorSprite
inputs, the native commit differs from hardware presentation, or attack artwork changes the player
anchor.

## Re-confirmed 2026-08-22

2026-08-22: committed native semantic actor path at 1f5e1fa; ROM gate byte-identical, 21/21 CTest and 16/16 selftest pass, 2936-frame oracle 5/5 and active-attack oracle 3/3 with zero differences.

## Re-confirmed 2026-08-22

Re-verified on the final native checkpoint: the exact oracle compared 5/5 semantic actors, 3168/3168 atlas bytes, and 64/64 palette bytes with zero differences; the render produced 20 distinct semantic quads and the camera anchor remains entity-derived.

## Re-confirmed 2026-08-22

Post-commit native render resolves 5/5 semantic actors and emits 20 quads from NativeActorState with zero OAM inputs; baseline/vine mapping only enriches those semantic actors and does not read OAM.

## Re-confirmed 2026-08-25

world/app regressions keep one semantic ActorSprite per object, carry its stable X/Z plus projected Y through the live scene, and do not introduce any OAM input. Full 25/25 Clang verifier passed.

## Re-confirmed 2026-08-27

Commit e6827ce passed native actor, world, and app regressions in the full 25/25 verifier; the terrain ownership change did not add any OAM read or alter one-billboard-per-semantic-object ownership.

## Re-confirmed 2026-08-28

The 2026-08-28 complete gate passed native actor tests and the real Vulkan room render completed without OAM ownership entering the semantic actor path; the terrain-only calibration did not alter actor ownership.
