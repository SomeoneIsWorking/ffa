---
id: 38
title: Feeding the verified door path into the explorer's grid made it worse: coordinate frames differ
status: open
symptom: Explorer::walkable using the real door path drops ffa.state from 2476 steps to 155
tags: explorer
created: 2026-08-11
updated: 2026-08-11
---

Feeding the now-verified door path into Explorer::walkable made the explorer WORSE, and the rule is
not what is wrong with it.

MEASURED, 20,000 frames, against ba7c25f:
  ffa.state   4 rooms / 2476 steps  ->  3 rooms /  155 steps
  dx.state    2 rooms / 2215 steps  ->  2 rooms / 1100 steps
Reverted.

WHY, and this is the part worth keeping. The door path is verified 456/456 against the game's own
calls (claim C028), so the transcription is right. What is wrong is the COORDINATES the explorer
hands it. The game's chain is:

  getObjectPositionAndCollisionInfo ($0678)   D = (y>>3)-2,  E = (x>>3)-1
  the call site                               south inc D / east inc E / west dec E / north dec D
  checkObjectTileCollisions ($18c0)           one more inc D

so by the time checkTileCollision sees D and E they carry a DIRECTION-SPECIFIC adjustment. The
explorer's BFS grid is in (D+1, E) space -- it bakes in the checkObjectTileCollisions inc D and
nothing else -- and then asks about a neighbouring cell rather than about the player's own cell
plus a heading. Those are different questions.

It did not matter before because kDoorDependent was answered by a hand-drawn "doorways are in the
middle of an edge" heuristic, which is coordinate-insensitive. The real path is the opposite: it
increments E at $19d9, tests bit 0 of that E at $19f9, and steps E again at $19c6. Off-by-one in E
flips the verdict on half the cells, which is exactly the shape of the regression.

WHAT WOULD ACTUALLY FIX IT: give the explorer the game's chain instead of a grid. Ask "from the
player's real (x,y), heading dir, what does the rule say" -- applying $0678, the call-site
adjustment for dir, and the $18c0 inc D -- rather than "is grid cell (d,e) walkable". That is a
real piece of work and it is the correct one; the heuristic stays until it is done.

DO NOT re-try the naive substitution. The rule being verified is not sufficient; it has to be
called the way the game calls it.
