---
id: C124
kind: claim
status: falsified
created: 2026-08-30
tags: love,combat,shield,S010,S014,S016
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/collision_direction.lua, love/game/combat.lua
falsified_on: 2026-08-30
---

## Claim

FFA NPC directional shields block a colliding player attack only when stat-row byte +`$05` bit `$40`
is set and the target facing overlaps `checkObjectsCollisionDirection` from attack object to target;
the block occurs before elemental checks and damage RNG.

## Evidence

The byte-identical bank03 `npcTestShield` routine at `$4931-$4954` reads stat byte +`$05` bit `$40`,
calls bank00 `checkObjectsCollisionDirection` at `$039a-$0409`, intersects that result with the target
object direction, and branches before `getRandomByte`.

## What would falsify it

A byte-identical source correction or live collision trace shows a different shield-enable bit,
direction ordering, or RNG order.

## FALSIFIED 2026-08-30

Bank00:`$039a` swaps B/C before subtracting coordinates and returns the original
**target-to-interactor** direction; C124 and the first port described/tested the opposite
interactor-to-target vector by following the misleading routine comment. C125 supersedes it and
`love/game/collision_direction.lua` implements the corrected register flow.

Kept because the mistake is the durable lesson: the routine's own comment is not evidence.
