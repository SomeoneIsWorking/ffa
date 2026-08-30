---
id: C112
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,actions,re
depends: godot/game/npc_melee_motion.gd#dispatch, godot/game/native_npc_actor.gd#_dispatch_current_action
reconfirmed: 2026-08-30
verified_at: 2026-08-30 03:57:41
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

## Re-confirmed 2026-08-30

2026-08-30 byte-identical live NPC oracle: all 16 $b0-$bf actions × four directions × two verdicts, 128/128 cases and 17,408/17,408 behavior ticks exact; pending pose, position, runtime +6, and toggle state compared.

## Re-confirmed 2026-08-30

2026-08-30 post-change full verifier: byte-identical live oracle matched all 128/128 forced $b0-$bf action/direction/verdict cases and 17,408/17,408 behavior ticks exactly, including position, pending pose, runtime +6, and toggle state.
