---
id: C030
kind: claim
status: holds
created: 2026-08-11
tags: collision,method,explorer
depends: src/probe/collision_check.cpp, src/probe/explorer.cpp
---

## Claim

Accuracy against the game's own calls does not predict planning value: the explorer's 65%-accurate doorway heuristic explores better than the 100%-accurate door path, because the two answer different questions.

## Evidence

Same 46 player door calls from tests/fixtures/enemies.log, scored against the Z flag the game branched on: door path 29 answered / 29 agreed / 0 disagreed; heuristic 30 agreed / 16 DISAGREED. Edge audit over rooms actually entered: door path permits 110 outward steps vs the heuristic's 83 (ffa.state, 272 ring cells). Planning outcome over 20,000 frames: heuristic 4 rooms / 2476 steps, door path 3 rooms / 155 steps. Both the accuracy gap and the permission gap point opposite to the planning outcome, which rules out 'too strict' and 'too inaccurate'. QUALIFIED 2026-08-12: the ROOM half of the planning outcome (4 vs 3) is worthless — instrument I011 showed a room count cannot distinguish a tour from a two-room oscillation, and on dx.state 79% of transitions are one ping-pong pair. The STEP half (2476 vs 155, a 16x gap) is unaffected, because steps count frames the player actually moved and a bounce accumulates them too. The claim rests on the step gap and the two scoring gaps; cite those, not the room count. Not re-run — this is a narrowing of what the existing evidence supports, not a new measurement.

## What would falsify it

A per-cell diff showing the heuristic's 16 wrong answers are irrelevant to routing while the door path's permissions are not — i.e. an account where accuracy DOES explain the outcome after all. Also falsified if a planner using the door path with a correctly reconstructed C (not the synthesised one) explores as well as the heuristic; that would make this a reconstruction bug rather than a difference of question. Note the 46-call sample is one fixture on maps $01/$04.
