---
id: C074
kind: claim
status: holds
created: 2026-08-22
tags: render,sprites,re
depends: src/app/native_actors.cpp#NativeActorState::observe_call, src/app/live_scene.cpp#build_live_scene, src/world/diorama_mesh.cpp#build_actor_sprite_batch
reconfirmed: 2026-08-22
verified_at: 2026-08-22 14:04:28
---

## Claim

The shipping HD-2D actor path preserves semantic object ownership without reading OAM.

## Evidence

NativeActorState observes setMetaspriteForObject before shadow OAM emission and build_actor_sprite_batch emits exactly one billboard per object. The 2936-step enhanced crossing replay compared 5/5 observed actors against object-owned hardware pairs with 0 differences (3 newest, 2 one-call hardware lag); active attack frame 55 compared 3/3 with 0 differences; world_tests fixes the two-touching-actor case at 2 actors and 8 quads.

## What would falsify it

Any shipping build_live_scene call reads machine.oam or build_actor_sprite_batch merges two ActorSprite inputs; or --check-native-actors reports a difference outside its explicitly counted one-call hardware latch.

## Re-confirmed 2026-08-22

2026-08-22: committed native semantic actor path at 1f5e1fa; ROM gate byte-identical, 21/21 CTest and 16/16 selftest pass, 2936-frame oracle 5/5 and active-attack oracle 3/3 with zero differences.
