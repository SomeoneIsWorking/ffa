---
id: 147
title: LÖVE has no player shield-contact reaction owner
status: open
symptom: A blocked frontal contact stops before damage but nothing applies bank03's post-block timers, collision class, push, or direction bits.
tags: love,combat,shield,contact,reaction,ffa,oracle
created: 2026-09-30
updated: 2026-09-30
state-items: S010,S017
---

## Root cause

Claim C126 records the guest transition at bank03:`$469b..$46d0`: behavior delay and damage timer
become 1, the collision low nibble is preserved under class `$b0`, `pushObject` receives `$80` OR the
player direction, success moves the target by its speed, writes target direction `$90` OR direction
and sets player direction bit `$40`.

`love/game/player_shield_block.lua` owns the decision only and `love/game/attack_runtime.lua` returns
immediately on a shielded hit. `love/game/damage_reaction.lua` is the *hit* reaction (collision class
`$10`, damage timer `$3c`) and must not be substituted. `love/game/npc_collision_adapter.lua`'s
`preflight` is the NPC *action* move check, not `pushObject`'s boundary/tile/NPC triple, and never
returns a push verdict. A scan of 14 owner entry points under `love/game`, `love/assets` and
`love/world` found 8 of the 10 compared fields with no owner; `player_direction` is only coincidentally
present (the two owners return facing masks 1/2/4/8, never the object byte `$40 | direction`).

## Required resolution

Add one owner for the contact reaction (timers, collision class, push verdict and direction, target
displacement, player direction bit), then restore `tools/check_player_shield_contact_oracle.py`
retargeted at a new `love/oracle/player_shield_contact.lua`. The retained guest producer writes 8/8
cases (four cardinals x boundary-blocked/successful push). Acceptance: 8/8 exact, mutation rejected.
