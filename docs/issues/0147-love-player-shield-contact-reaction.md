---
id: 147
title: LÖVE has no player shield-contact reaction owner
status: resolved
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

## Resolution (2026-09-30)

`love/game/player_shield_contact_reaction.lua` owns the reaction: both target timers become 1, the
collision byte becomes `low nibble | $b0`, the push direction is `$80` OR the player's direction byte,
and a push that moved the target writes its `$90` direction byte, its new source pixels/position and
the player's `$40` bit. The push's boundary, source-tile and movement/scale rules are the existing
`love/game/npc_motion.lua` owner's, not restated. The decision owner
`love/game/player_shield_block.lua` and the hit reaction `love/game/damage_reaction.lua` are untouched.

`love/oracle/player_shield_contact.lua` runs the reaction over a real authored Rabite contact (the
guest's fixture is in-RAM objects with the three `pushObject` gates stubbed, so the LÖVE leg builds its
own contact in `data/diorama/terrain` with the same player direction byte and the same object speed
and reports which real gate blocked the push). `tools/check_player_shield_contact_oracle.py` compares
the two legs: **8/8 exact**, the live mutation of the target direction byte to `$11` is rejected, and
the comparator selftest rejects changed reaction fields, a wrong gate denominator and a 7/8 matrix.
The guest producer now also reports the target's object speed byte and its pre-call source pixels, so
the displacement is compared as a measurement. Claim C126 re-verified; instrument I042 recorded.

Still open (not in this issue's scope): `love/game/attack_runtime.lua` still returns immediately on a
shielded hit, so no session schedules the reaction yet.
