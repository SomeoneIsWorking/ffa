---
id: C126
kind: claim
status: holds
created: 2026-08-30
tags: love,shield,contact,reaction,npc,push,ffa
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/player_shield_block.lua, love/game/damage_reaction.lua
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
behavior delay/damage timer 1.

## What would falsify it

Any real `enemyCollisionHandling` call with the same shield gate and push boundary outcome produces a
different timer, collision, direction, or speed-scaled position transition, or the live comparator
diverges after source changes.

## LÖVE status

**No LÖVE owner.** `love/game/player_shield_block.lua` owns the decision only, and
`love/game/attack_runtime.lua` returns immediately on a shielded hit; nothing maps bank03's
post-block mutations, and `love/game/damage_reaction.lua` is the *hit* reaction (collision class
`$10`, damage timer `$3c`), which must not be substituted for it. Issue 0145 names the missing owner
and the comparator to rebuild (`tools/check_player_shield_contact_oracle.py`).
