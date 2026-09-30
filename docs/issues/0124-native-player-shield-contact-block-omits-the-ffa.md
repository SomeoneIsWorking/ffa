---
id: 124
title: Native player shield contact block omits the FFA post-block reaction
status: open
symptom: A frontal element-matching contact is blocked before damage, but the native session does not yet apply bank03:$469b..$46d0 runtime delay, damage-timer, collision-class, push, and direction side effects.
tags: love,native-game,combat,shield,contact,reaction,ffa,s016
created: 2026-08-30
updated: 2026-09-30
---

## Root cause

`FfaPlayerShieldBlock.contact` owns the decision only, and `NativeGameSession._apply_enemy_contact_damage` returns immediately on that decision. No native owner yet maps the source post-block mutations after bank03 has passed through `checkObjectsCollisionDirection` and several B/C save/restore/swap operations.

## Required proof

Establish the exact affected object IDs and resulting runtime/object bytes with a live guest trace, then map the evidenced delay, +8 timer, collision-class, push, and direction changes into the existing target/actor/player owners without guessing or duplicating physics.

### Resolution (2026-08-30)
The byte-identical guest oracle now covers all four cardinal directions and boundary-blocked/successful pushes. The native reaction applies both target timers, collision class, speed-scaled push, target direction, and player direction bit through the production roster/actor/player owners; 8/8 live differential cases are exact and a mutation is rejected.

## LÖVE product status (2026-09-30)

The LÖVE owner now exists and is differentially re-verified: `love/game/player_shield_contact_reaction.lua` matches the same guest producer 8/8 (claim C126, instrument I042, issue 0147). The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.
