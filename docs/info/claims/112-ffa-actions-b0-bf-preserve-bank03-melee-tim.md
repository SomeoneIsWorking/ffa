---
id: C112
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,actions,re
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_melee_motion.lua, love/game/npc_actor.lua
---

## Claim

FFA actions `$b0-$bf` preserve bank03 melee timing, pending pose selection, and coordinate toggles
while aliasing the existing `$50-$5f` movement profiles.

## Evidence

The byte-identical disassembly anchors `$53b7` and its 35-byte phase stream; the owner uses that
table, the runtime `+3` one-tick pending pose selector, six NPC_DATA pose bytes, the phase-zero
preflight, the profile alias, and modulo-256 coordinate toggles at returned phases 9 and 27.

## What would falsify it

the supported ROM or a live `$b0-$bf` action produces a different phase, pose selector, pose timing,
profile result, coordinate toggle, collision lifecycle, or termination

## LÖVE status

`love/game/npc_melee_motion.lua` (`MeleeMotion.dispatch`) owns the family;
`love/game/npc_actor.lua` consumes the pose override; `love/selftest.lua` asserts the phase-zero
advance, `pending_pose_selector == 0` and the collision restoration on completion.

Restored unverified: the live differential (128/128 cases, 17,408/17,408 ticks) needs the retargeted
`tools/check_npc_action_oracle.py`; issue 0145 names the missing owners and that oracle.
