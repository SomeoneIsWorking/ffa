---
id: C029
kind: claim
status: falsified
created: 2026-08-11
tags: collision,re,blocked
depends: src/probe/explorer.cpp, src/world/collision.cpp
falsified_on: 2026-08-11
---

## Claim

Bit 7 of the C register participates directly in the door path's verdict at $19bc ((C>>7) XOR (D&1)), and its meaning is unread — so the door path cannot be evaluated for a move the game did not make.

## Evidence

ffa --trace over tests/fixtures/enemies.log: C arrives at $19bc with bit 7 set on 5 of 26 calls and at $19f1 on 7 of 27. Substituting a synthesised C (direction bits only, bit 7 clear) into the explorer's planner cost ffa.state 2476 -> 155 steps and dx.state 2215 -> 1100; an A/B holding the corrected coordinate chain fixed and swapping only the door verdict restored both exactly, so the door verdict is the cause and the coordinates are not (issue #38).

## What would falsify it

Reading what bit 7 of C is set from — trace back from the 'pop BC' at $06f3. If it turns out derivable from state a planner has (position, facing, object flags), then a planner CAN supply it and this claim is wrong. Also falsified if a run shows bit 7 never set for the PLAYER specifically: the counts above do not separate player calls from enemy ones.

## FALSIFIED 2026-08-11

Counted for the PLAYER alone, via the probe's wObjectIDCopy filter rather than --trace: 0 of 29 player door calls on tests/fixtures/enemies.log arrived with bit 7 of C set. The 5-of-26 and 7-of-27 figures behind this claim came from --trace, which sees EVERY object, and this claim's own falsifier warned those counts did not separate the player from enemies. They did not. For the player, a synthesised C with bit 7 clear matched on every call in this fixture, so bit 7 does not explain the explorer regression. WHAT SURVIVES: the A/B result that the DOOR VERDICT (not the coordinate chain) causes the regression — that was measured by swapping only the verdict and is unaffected. The MECHANISM is now unknown again. Next measurement: count how many EDGE cells the real rule calls passable versus the doorway heuristic; if the real rule calls every edge cell blocked for a hypothetical query, the planner can never target an exit and 155 steps is just the random fallback.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
