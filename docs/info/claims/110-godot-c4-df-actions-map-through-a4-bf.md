---
id: C110
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,actions,re
depends: godot/game/npc_collision_adapter.gd#dispatch_alternate, godot/game/native_npc_actor.gd#_dispatch_current_action
reconfirmed: 2026-08-30
verified_at: 2026-08-30 03:57:41
---

## Claim

Godot actions `$c4-$df` map through bank03 wrapper arguments `$a4-$bf` to 28 one-step `$7647`
profiles at `$7fac-$7ffd`, using signed X/Y deltas and completing on the following `$80` phase.

## Evidence

`scripts/build-rom.sh` rebuilt the disassembly byte-identical to the supplied FFA ROM. The bank03
action table selects wrappers `$c4-$df`, those wrappers load `$a4-$bf`, and `call_03_5535` passes
that value as E to bank01 `call_01_7647`. Its `data_01_776f + 2*E` lookup reaches all 28 pointer
slots `$78b7-$78ed`, whose targets are consecutive three-byte records `$7fac-$7ffd`: one signed
X/Y pair plus `$80`. The independent expected-record table in
`npc_collision_adapter_self_test.gd` checks 28/28 mappings and displacements, all four direction
transforms, phase-zero allowed and blocked results, and phase-one completion without a second
floor query. `native_npc_actor_self_test.gd` checks the composed actor lifecycle. The complete
Godot project check passed after the shared `$7647` axis-order correction.

## What would falsify it

the supported ROM or a live `$c4-$df` oracle action selects a pointer, signed displacement,
direction transform, phase result, or termination different from the recorded mapping, or the
native actor diverges from that action lifecycle

## Re-confirmed 2026-08-30

The byte-identical ROM gate, exhaustive 28-profile adapter test, actor lifecycle test, and complete Godot verifier pass after sharing the phase-zero preflight and modeling collision-low-nibble clear/restore.

## Re-confirmed 2026-08-30

Commit 8be1ee8 contains the byte-identical-ROM-backed 28-profile adapter, collision lifecycle, actor composition, and passing complete Godot verifier.

## Re-confirmed 2026-08-30

2026-08-30 byte-identical live NPC oracle: all 28 $c4-$df actions × four directions × two verdicts, 224/224 cases and 1,120/1,120 behavior ticks exact; runtime +6 and collision-call multiplicity compared; full Godot focused tests pass.

## Re-confirmed 2026-08-30

2026-08-30 post-change full verifier: byte-identical live oracle matched all 224/224 forced $c4-$df action/direction/verdict cases and 1,120/1,120 behavior ticks exactly, including runtime +6 and collision-call multiplicity.
