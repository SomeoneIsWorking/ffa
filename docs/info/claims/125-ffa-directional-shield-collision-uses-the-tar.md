---
id: C125
kind: claim
status: holds
created: 2026-08-30
tags: love,combat,shield,S014,S016
depends: third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank03_npc.asm, third_party/FFA-Disassembly/src/bank09_projectiles.asm, love/game/collision_direction.lua, love/game/player_shield_block.lua, love/game/combat.lua
---

## Claim

FFA directional shield collision uses the target-to-interactor vector, while player shielding
reverses it to face the hostile object; contact requires shared bit `$80` and projectiles require
any shield/element overlap before damage RNG.

## Evidence

Byte-identical source bank00:`$039a..$0409` swaps B/C before coordinate subtraction;
bank03:`$4659..$46d3` and bank09:`$43cb..$4409` apply reversal, facing, main-state, and element
gates.

## What would falsify it

A live guest trace showing a different B/C ordering, frontal decision, element gate, main-state
gate, projectile lifetime, HP result, or RNG transition falsifies the corresponding rule.

## LÖVE status

`love/game/collision_direction.lua` (`between`/`reverse`) is the single direction authority,
`love/game/player_shield_block.lua` applies the source facing/main-state/element gates, and
`love/game/combat.lua` (`first_player_attack_hit`) returns the blocked first hit before damage RNG.
`love/selftest.lua` asserts frontal, reversed-facing, same-position, diagonal and no-shield outcomes
and a shield-blocked projectile that consumes no RNG.

Restored unverified: no live guest-vs-LÖVE NPC-shield differential exists; issue 0149 records it.
