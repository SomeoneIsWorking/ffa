---
id: C112
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,actions,re
depends: godot/game/npc_melee_motion.gd#dispatch, godot/game/npc_object_jump.gd#step_profile, godot/game/native_npc_actor.gd#_consume_pose_override
reconfirmed: 2026-08-30
verified_at: 2026-08-30 02:19:12
---

## Claim

Godot actions $b0-$bf preserve bank03 melee timing, pending pose selection, and coordinate toggles while aliasing the existing $50-$5f movement profiles

## Evidence

The byte-identical disassembly anchors $53b7 and its 35-byte stream; npc_high_motion_self_test.gd exhausts every profile phase, table entry, blocked preflight, pending-pose timing, coordinate toggle, collision clear, and terminal restore. The complete Godot verifier passes.

## What would falsify it

the supported ROM or a live $b0-$bf action produces a different phase, pose selector, pose timing, profile result, coordinate toggle, collision lifecycle, or termination

## Re-confirmed 2026-08-30

The byte-identical ROM gate, 562-check high-motion suite, real-ROM behavior census, and complete Godot verifier pass on the current melee-motion implementation, pose-consumption path, and composed actor path.

## Re-confirmed 2026-08-30

Commit 8be1ee8 contains the byte-identical-ROM-backed melee-motion owner, exhaustive 562-check high-motion suite, real-ROM census, pose composition, and passing complete Godot verifier.
