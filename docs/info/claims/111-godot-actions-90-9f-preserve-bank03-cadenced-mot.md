---
id: C111
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,actions,re
depends: godot/game/npc_cadenced_motion.gd#dispatch, godot/game/native_npc_actor.gd#_dispatch_current_action
reconfirmed: 2026-08-30
verified_at: 2026-08-30 03:57:41
---

## Claim

Godot actions $90-$9f preserve bank03 cadenced-motion timing while aliasing the existing $50-$5f movement profiles

## Evidence

The byte-identical disassembly anchors $52a4/$52f8 and its 68-byte stream; npc_high_motion_self_test.gd exhausts every profile phase, delay entry, counter transition, blocked preflight, local-coordinate toggle, collision clear, and terminal restore. The complete Godot verifier passes.

## What would falsify it

the supported ROM or a live $90-$9f action produces a different delay, counter transition, profile phase, coordinate toggle, collision lifecycle, or termination

## Re-confirmed 2026-08-30

The byte-identical ROM gate, 562-check high-motion suite, real-ROM behavior census, and complete Godot verifier pass on the current cadenced-motion implementation and composed actor path.

## Re-confirmed 2026-08-30

Commit 8be1ee8 contains the byte-identical-ROM-backed cadenced-motion owner, exhaustive 562-check high-motion suite, real-ROM census, and passing complete Godot verifier.

## Re-confirmed 2026-08-30

2026-08-30 byte-identical live NPC oracle: all 16 $90-$9f actions × four directions × two verdicts, 128/128 cases and 18,464/18,464 behavior ticks exact; focused recursive-cadence regression passes.

## Re-confirmed 2026-08-30

2026-08-30 post-change full verifier: byte-identical live oracle matched all 128/128 forced $90-$9f action/direction/verdict cases and 18,464/18,464 behavior ticks exactly, including recursive cadence, position, delay, counter, runtime +6, and toggle state.
