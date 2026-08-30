---
id: C125
kind: claim
status: holds
created: 2026-08-30
tags: ffa,combat,shield,godot,S014,S016
depends: godot/game/object_collision_direction.gd#between, godot/game/player_shield_block.gd#contact, godot/game/combat_resolver.gd#first_player_attack_hit
reconfirmed: 2026-08-30
verified_at: 2026-08-30 08:55:49
---

## Claim

FFA directional shield collision uses the target-to-interactor vector, while player shielding reverses it to face the hostile object; contact requires shared bit $80 and projectiles require any shield/element overlap before damage RNG.

## Evidence

Byte-identical source bank00:$039a..$0409 swaps B/C before coordinate subtraction; bank03:$4659..$46d3 and bank09:$43cb..$4409 apply reversal, facing, main-state, and element gates. player_shield_block_self_test covers 15 direction/element/state cases; self_test covers corrected NPC front/back/diagonal/same-position semantics; the real-ROM session proves Bronze Shield contact/projectile blocks without HP or RNG changes.

## What would falsify it

A live guest trace showing a different B/C ordering, frontal decision, element gate, main-state gate, projectile lifetime, HP result, or RNG transition falsifies the corresponding rule.

## Re-confirmed 2026-08-30

The complete 2026-08-30 landing gate passed: all 48 Godot suites including 15 shield-rule and 98 real-ROM session checks, both live oracles with mutations rejected, 49/49 CTest, 16/16 application selftests, and all 56 aggregate clang-tidy translation units. Production Bronze Shield checks preserve HP/RNG on frontal contact and matching projectile blocks.
