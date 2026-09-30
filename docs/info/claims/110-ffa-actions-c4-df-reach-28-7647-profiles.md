---
id: C110
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,actions,re
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, third_party/FFA-Disassembly/src/bank01_player.asm, love/game/npc_collision_adapter.lua, love/game/npc_action.lua
---

## Claim

FFA actions `$c4-$df` map through bank03 wrapper arguments `$a4-$bf` to 28 one-step `$7647`
profiles at `$7fac-$7ffd`, using signed X/Y deltas and completing on the following `$80` phase.

## Evidence

`scripts/build-rom.sh` rebuilds the disassembly byte-identical to the supplied FFA ROM (10,795
symbols). The bank03 action table selects wrappers `$c4-$df`, those wrappers load `$a4-$bf`, and
`call_03_5535` passes that value as E to bank01 `call_01_7647`. Its `data_01_776f + 2*E` lookup
reaches all 28 pointer slots `$78b7-$78ed`, whose targets are consecutive three-byte records
`$7fac-$7ffd`: one signed X/Y pair plus `$80`.

## What would falsify it

the supported ROM or a live `$c4-$df` oracle action selects a pointer, signed displacement,
direction transform, phase result, or termination different from the recorded mapping, or the
native actor diverges from that action lifecycle

## LÖVE status

`love/game/npc_collision_adapter.lua` (`dispatch`) owns the shared `$5499` phase-zero preflight and
the `$7647` profile alias, and `love/game/npc_action.lua` routes public action IDs to it;
`love/selftest.lua` exercises allowed advance, phase-one completion with collision restoration, and
both blocked verdicts (`authored_floor_occupancy`, `playfield_boundary`).

Restored unverified: the mutation-sensitive live differential (224/224 cases, 1,120/1,120 ticks)
lived in `tools/check_npc_action_oracle.py`, whose Godot native leg was deleted with the retired
tree. The LÖVE native leg is ported in `love/oracle/npc_action.lua` but cannot run yet — issue 0145
names the four missing `NpcActor`/`NpcCollisionAdapter` owners and the oracle to rebuild.
