---
id: C126
kind: claim
status: holds
created: 2026-08-30
tags: love,shield,contact,reaction,npc,push,ffa
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/player_shield_block.lua, love/game/player_shield_contact_reaction.lua, love/game/npc_motion.lua, love/game/damage_reaction.lua
---

## Claim

FFA contact shield reactions always set the target behavior delay and damage timer to 1 and preserve
its collision low nibble under class `$b0`; `pushObject` receives `$80` OR player direction. A
boundary block preserves both object directions and target position, while success moves the target
by its speed in that direction, writes target direction `$90` OR direction, and sets player
direction bit `$40`.

## Evidence

`scripts/build-rom.sh` rebuilds the supplied base ROM byte-identically. The retained guest producer
`src/app/player_shield_contact_oracle_main.cpp` invokes bank03:`$4641` for east/west/north/south with
real Bronze Shield and Rabite data, running the real `pushObject` while forcing its boundary
outcome, and records all eight direction/outcome cases: push directions `$81-$88`, player object
directions `65/66/68/72`, NPC directions `145-152`, collision class `$b1`, speed-6 displacement and
behavior delay/damage timer 1. It also reports the target's object speed byte and its source pixels
from before the call, so the displacement is a measurement and not an assumption.

## What would falsify it

Any real `enemyCollisionHandling` call with the same shield gate and push boundary outcome produces a
different timer, collision, direction, or speed-scaled position transition, or the live comparator
diverges after source changes.

## LÖVE status

`love/game/player_shield_contact_reaction.lua` is the owner: it writes both timers to 1, rewrites the
collision byte as `low nibble | $b0`, pushes with `$80` OR the player's direction byte, and only on a
push that moved the target writes its `$90` object direction byte, its new source pixels and position,
and the player's `$40` bit. The push's boundary, source-tile and movement/scale rules are not restated
there: it calls `love/game/npc_motion.lua`, the LÖVE owner of bank00 `processPhysicsForObject`, and
bank00 `$0988` shows `checkNpcsForCollisions` only reports into `secondaryCollisionHandling`, so it is
not a push gate. `love/game/player_shield_block.lua` remains the *decision* owner and
`love/game/damage_reaction.lua` the *hit* reaction; neither is duplicated.

`love/oracle/player_shield_contact.lua` drives the reaction over a real authored Rabite contact and
`tools/check_player_shield_contact_oracle.py` compares it against the guest 8/8 (instrument I042).

Re-verified 2026-09-30: the live differential is 8/8 exact and the mutation is rejected. Scheduling is
still open: `love/game/attack_runtime.lua` still returns immediately on a shielded hit.
