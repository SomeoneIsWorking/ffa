---
id: C111
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,actions,re
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_cadenced_motion.lua, love/game/npc_actor.lua
---

## Claim

FFA actions `$90-$9f` preserve bank03 cadenced-motion timing while aliasing the existing
`$50-$5f` movement profiles.

## Evidence

The byte-identical disassembly anchors `$52a4/$52f8` and its 68-byte delay stream; the owner uses
that exact stream, the runtime `+7` repeat counter, behavior delays 1/4, the phase-zero `$5499`
preflight, the profile alias, and modulo-256 coordinate toggles of both object coordinate bytes.

## What would falsify it

the supported ROM or a live `$90-$9f` action produces a different delay, counter transition, profile
phase, coordinate toggle, collision lifecycle, or termination

## LÖVE status

`love/game/npc_cadenced_motion.lua` (`CadencedMotion.dispatch`) is the single owner and
`love/game/npc_action.lua` routes `$90-$9f` to it; `love/selftest.lua` asserts the phase-zero
advance, the resulting behavior delay 4, counter and toggle counts through the composed actor.

Restored unverified: the live differential (128/128 cases, 18,464/18,464 ticks) needs the retargeted
`tools/check_npc_action_oracle.py`; issue 0145 names the missing owners and that oracle.
