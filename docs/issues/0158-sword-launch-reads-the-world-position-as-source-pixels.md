---
id: 158
title: The sword launch reads the authored world position as source pixels
status: open
symptom: Pressing attack with the player at a non-integer authored x (e.g. one 1/16 step east of the New Game spawn) raises "attempt to index local 'candidate' (a nil value)" in love/game/active_attack.lua, and App:update fails.
tags: love,attack,combat
created: 2026-10-08
updated: 2026-10-08
state-items:
---

## Reproduction

`luajit scratch/special-effect/drive_sword.lua <repo>` runs New Game, moves the player from x = 77 to
x = 77.0625 and presses Z. `App:update` raises the error above.

## Cause

`love/game/active_attack.lua:ActiveAttack:_apply_record` computes the record destination as
`AttackPlacement.candidate(self.source_position, record)`. `self.source_position` is the authored
world position that `App:start_attack` passes in (`simulation.position`), not the player's unsigned
source pixels. `candidate` accepts only integer bytes, so a fractional x returns nil.

At an integer x it does not crash, but it is still wrong: the destination uses world x and the floor
height `y` as source X/Y. `AttackRuntime:_placement_verdict` projects the anchor correctly before the
collision query, but the slot's own position bytes come from the unprojected value. The selftests
pass `{ x = 64, y = 64, z = 0 }`, where the two spaces coincide.

## Proper fix

Give the slot the player's projected source position at launch, which is the guest's player object
Y/X in attackObjectFunctionNormal. Then add a launch selftest at a fractional authored position.

Topple's arrival puts the player at a fractional authored x (7.5 in 0E(0,1)), so any attack there
crashes; the touch and room-load selftests press Z only to acknowledge messages.
