---
id: C124
kind: claim
status: falsified
created: 2026-08-30
tags: ffa,godot,combat,shield,S010,S014,S016
depends: third_party/FFA-Disassembly/src/bank03_npc.asm#npcTestShield, third_party/FFA-Disassembly/src/bank00.asm#checkObjectsCollisionDirection, godot/game/combat_resolver.gd#first_player_attack_hit, godot/app/native_game_session.gd#_resolve_active_attack_hit
falsified_on: 2026-08-30
---

## Claim

FFA NPC directional shields block a colliding player attack only when stat-row byte +$05 bit $40 is set and the target facing overlaps checkObjectsCollisionDirection from attack object to target; the block occurs before elemental checks and damage RNG.

## Evidence

The byte-identical bank03 npcTestShield routine at $4931-$4954 reads stat byte +$05 bit $40, calls bank00 checkObjectsCollisionDirection at $039a-$0409, intersects that result with the target object direction, and branches before getRandomByte. Forty-four focused native-game checks cover dominant axes, exact diagonals, same-position facing, facing-away, and no-shield cases; the 95-check real-ROM production session forces the semantic shield input and proves pending damage zero plus unchanged RNG.

## What would falsify it

A byte-identical source correction or live collision trace shows a different shield-enable bit, direction ordering, or RNG order; or a production shield-facing hit queues damage or advances native RNG.

## FALSIFIED 2026-08-30

Bank00:$039a swaps B/C before subtracting coordinates and returns the original target-to-interactor direction; C124 and the first native port described/tested the opposite interactor-to-target vector by following the misleading routine comment.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
