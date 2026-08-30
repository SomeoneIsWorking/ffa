---
id: 123
title: Native player never blocks frontal contact or projectiles with the equipped shield
status: resolved
symptom: The starting Bronze Shield is equipped, but a frontal Rabite touch or element-matching projectile always damages the native player.
tags: godot,native-game,combat,shield,contact,projectile,ffa,s016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

`FfaPlayerCombatInputs.refresh_state` projects weapon, helm, and armor combat fields but omits the equipped shield element mask. `native_game_session.gd` therefore routes every overlapping enemy touch and projectile directly into damage/RNG without the source directional-and-element gate at bank03:$4659..$46d3 and bank09:$43cb..$4409.

## Required proof

Port the shared `checkObjectsCollisionDirection` semantics once; prove front/back/diagonal/same-position gates, contact bit-$80 policy, projectile element-overlap policy, main-state bypass, and production Bronze Shield integration before damage RNG.

### Note (2026-08-30)
The source-grounded directional and element decision is implemented for native contact and projectiles, including main-state bypass, equipped-shield projection, projectile consumption, and pre-RNG production coverage. The bank03:$469b..$46d0 post-contact reaction remains unresolved because register ownership after the routine swaps B/C must be established before mapping its delay/collision/push mutations.

### Resolution (2026-08-30)
Projected equipped shield elements, added one shared collision-direction authority, and composed source-facing/main-state/element gates before contact/projectile damage RNG. Fifteen pure shield checks and 98 real-ROM session checks prove Bronze Shield contact/projectile blocks preserve HP/RNG; the complete landing gate passed. The independently completable bank03 post-contact reaction moved to issue #124.
