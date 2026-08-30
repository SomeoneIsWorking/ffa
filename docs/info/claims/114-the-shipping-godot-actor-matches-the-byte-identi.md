---
id: C114
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,oracle
depends: godot/game/native_npc_actor.gd#_dispatch_current_action, godot/game/npc_cadenced_motion.gd#dispatch, godot/game/npc_melee_motion.gd#dispatch, godot/game/npc_collision_adapter.gd#dispatch_alternate, tools/check_npc_action_oracle.py#compare_ticks
---

## Claim

The shipping Godot actor matches the byte-identical guest npcRunBehavior routine for all public high NPC actions $90-$9f, $b0-$bf, and $c4-$df across all four directions under forced allowed and blocked collision verdicts.

## Evidence

2026-08-30 tools/check_npc_action_oracle.py: 480/480 cases and 36,992/36,992 behavior ticks exact; 240/240 allowed, 240/240 blocked, 120/120 per direction; injected after.phase mutation rejected at 90.east.allowed tick 0.

## What would falsify it

Any byte-identical rerun with the same forced case matrix reports a guest/native tick-key or compared-state difference, or the comparator accepts a one-field mutation.
