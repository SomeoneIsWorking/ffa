---
id: 38
title: Feeding the verified door path into the explorer's grid made it worse: coordinate frames differ
status: resolved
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

### Note (2026-08-11)
CORRECTION — THIS ISSUE'S DIAGNOSIS WAS WRONG, MEASURED.

It blamed the coordinate chain: the explorer asking "is grid cell (d,e) walkable" where the game
asks "from this position, heading this way". That chain has now been implemented properly --
can_step() applies $0678, the direction-specific call-site adjustment ($0719/$074e/$0786/$07bd) and
$18c0's inc D, and the BFS grid holds BASE coordinates instead of baking in one of them.

The numbers did not move. At all:

  naive substitution     ffa.state 155 steps,  dx.state 1100
  correct chain          ffa.state 155 steps,  dx.state 1100

An A/B settled it: correct chain + the OLD door heuristic restores the baseline exactly
(ffa.state 4 rooms / 2476, dx.state 2 rooms / 2215). So the coordinate chain was never the cause.
The DOOR VERDICT is.

THE REAL CAUSE: C IS NOT RECONSTRUCTIBLE FOR A HYPOTHETICAL MOVE. $19bc's entire verdict is
(C >> 7) XOR (D & 1). Bits 0-2 of C are the direction, which a planner knows -- but bit 7 is
something else and is unread. Traced over tests/fixtures/enemies.log, C reaches $19bc with bit 7
set on 5 of 26 calls and $19f1 on 7 of 27, so a synthesised C (bit 7 always clear) inverts roughly
a quarter of door verdicts. That is precisely the shape of the regression.

This is why the rule can be verified 456/456 and still be unusable here: the probe reads the real C
out of the guest, and a planner cannot. The verified set is calls the game MADE; asking the rule
about a move nobody made needs an input nobody has.

WHAT IS KEPT: the corrected coordinate chain, because it is right and costs nothing (measured
identical). The door class keeps the doorway heuristic, now with the reason written beside it.

WHAT WOULD UNBLOCK IT: read what bit 7 of C means. Grep back from `pop BC` at $06f3. Until then a
planner cannot use the door path, and no amount of coordinate work changes that.

METHOD LESSON, and it is the third time this project has hit it: a plausible root cause that
explains the symptom is not a root cause. The coordinate story was coherent, specific, and cited
real addresses. The A/B took two minutes and killed it. Run the A/B first.

### Note (2026-08-11)
SECOND CORRECTION — the bit-7 explanation is ALSO wrong, and it was falsified by the check its own
claim asked for.

Claim C029 said $19bc's (C >> 7) XOR (D & 1) was the blocker, citing --trace counts of 5-of-26 at
$19bc and 7-of-27 at $19f1. Its falsifier noted those counts did not separate the player from
enemies. Counted for the PLAYER alone, through the probe's wObjectIDCopy filter: 0 of 29 player
door calls had bit 7 set. A synthesised C with bit 7 clear would have been right every time.
C029 is falsified.

WHAT STILL STANDS, because it was measured by swapping one thing:
  correct coordinate chain + real door path        ffa 155 steps,  dx 1100
  correct coordinate chain + doorway heuristic     ffa 2476 steps, dx 2215
The DOOR VERDICT is the cause. The coordinate chain is not (fixing it moved nothing).

WHAT IS UNKNOWN: why the verified rule plans worse than a guess. The honest framing, without a
third story: the rule is right about calls the game MADE, and a planner asks about moves nobody
made. A door opens given state the planner does not have, so "correct" and "useful for planning"
are not the same property. An optimistic guess that observation corrects beats an accurate refusal
that ends the search.

One measurement that has NOT been done and would settle it: count how many EDGE cells the real rule
calls passable for a hypothetical outward step. If that is zero, the planner can never target an
exit and 155 steps is just the random fallback, which fits.

WHAT IS KEPT: the corrected coordinate chain, which is right and measured identical, and the shared
room_attr.h so the probe and the explorer cannot drift. The door class keeps the heuristic.

METHOD, now three for three on this issue: a plausible root cause that explains the symptom is not
a root cause. Both wrong explanations were specific, cited real addresses, and had numbers. The A/B
took two minutes; the player-only count took five. Measure the discriminator before writing the
story.

### Note (2026-08-11)
THE OUTSTANDING MEASUREMENT IS DONE, AND IT KILLED THE THIRD EXPLANATION TOO.

The guess recorded here was: the real door path calls every edge cell blocked for a hypothetical
outward step, so the planner can never target an exit and 155 steps is just the random fallback.

Measured, by an edge audit that walks the boundary ring of every room the explorer actually enters
and asks BOTH rules whether an outward step is allowed:

  ffa.state   4 rooms, 272 ring cells:  real door path 110 outward steps,  heuristic 83
  dx.state    2 rooms, 136 ring cells:  real door path  70 outward steps,  heuristic 86

The opposite of the guess. On ffa.state -- the state where the regression is worst, 2476 steps down
to 155 -- the real path is MORE permissive than the heuristic, not less. So "the planner cannot
find an exit" is wrong.

WHAT THIS REFRAMES: the failure is MISPLACED PERMISSION, not refusal. A real room has one or two
exits, so both rules are wrong by a wide margin -- 110 and 83 against a truth of about 2. The
heuristic is wrong in a way that concentrates its guesses where doors actually are (the middle of
an edge); the real path spreads its permissions elsewhere, so the planner routes to a false exit,
bumps a wall, learns a block, and replans. ffa.state's run shows exactly that: 790 learned blocks
against 155 steps.

That also explains why an accurate rule loses to a guess without either being contradictory. The
rule is right about the question the GAME asks -- can this object, in this state, cross this tile
now. It is not an answer to the question a planner asks -- is there a way out over there. Those
differ wherever passability depends on state the planner has not got.

The edge audit is now permanent (Explorer::audit_edges, reported every run), so the next attempt
starts with the number rather than a story.

STILL OPEN: which specific cells the real path opens that the heuristic does not, and whether any
of them is a genuine exit. That is a per-cell diff, not a count, and it is the next measurement.

### Note (2026-08-11)
PER-CELL SCORING AGAINST REAL EXITS: BUILT, AND IT CANNOT SETTLE THIS YET. Recording the dead end
so the next session does not build it again.

Explorer::score_real_exit() scores both rules against the positive class -- the cell and heading
the player held when the room actually changed, which the game just proved was a walkable exit.
That is the right discriminator in principle: the edge audit counts PERMISSIONS (the negative side)
and this counts RECALL on exits that really happened.

The sample is the problem. ffa.state produced 1 scored exit in 20,000 frames and dx.state 0. Both
rules score identically on that, and would whether or not they differ. The instrument now warns
below 5 rather than printing "1 of 1" as though it were a score.

WHY IT CANNOT GROW: the sample is the explorer's own room changes, so a run that explores badly
cannot produce the evidence needed to explain why it explores badly. Circular, and not fixable by
running longer -- a 200,000-frame run yields 2 to 4 room changes, the same as 20,000.

WHAT WOULD BREAK THE CIRCLE, in rough order of cost:
  1. Score against a RECORDED HUMAN session instead of the explorer's own. tests/fixtures has
     replayable input logs; a log that walks through several doors gives a real positive class with
     no dependence on the planner. This is the cheap one and should be tried first.
  2. Score against the guest's own successful moves rather than room changes -- the probe already
     identifies every player call to checkTileCollision and its verdict, so every PASSABLE verdict
     at a boundary cell is a positive. Much bigger sample, no new play needed.
  3. Diff the two rules cell by cell over the ring and inspect where they disagree by hand against
     the room's actual geometry.

(2) is probably the answer and reuses machinery that exists.

### Note (2026-08-11)
MEASUREMENT (2) DONE, and it produces the number this issue was missing. The probe now scores the
EXPLORER'S HEURISTIC on the same calls the real rule is scored on -- the game's own player calls to
checkTileCollision, against the Z flag the game itself branched on.

  DOOR PATH   46 door calls: 29 answered, 29 agreed, 0 disagreed  (17 declined, encoding-1)
  HEURISTIC   the same 46:   30 agreed, 16 DISAGREED

So the heuristic is about 65% accurate where the door path is 100% on everything it will answer.
The less accurate rule is the one that plans better. That is now measured from two independent
directions and is not an artifact of a wandering run.

THE PICTURE, with all three numbers together:
  real door path   100% accurate on the game's calls,  110 ring permissions,  plans WORSE
  heuristic         65% accurate on the game's calls,   83 ring permissions,  plans BETTER

Both the accuracy gap and the permission gap point the "wrong" way, which rules out the two easy
stories (too strict, too inaccurate). What is left is that the two rules answer different
questions. The door path answers "may this object cross this tile in the state it is in NOW", which
is what the game asks and what the probe can verify. A planner asks "is there a way out over
there", about a cell the player is not standing on and a state that does not exist yet. A rule can
be exactly right about the first and useless for the second, and this is a case of it.

CONSEQUENCE FOR THE PORT, and it is the part that generalises beyond the explorer: verified-against-
the-game is the right bar for REIMPLEMENTATION and the wrong bar for PREDICTION. Anything in the
port that wants to know what the game WOULD do at a place the game has not been needs its own
evidence, not a citation of the collision gate.

STILL OPEN: which 16 calls the heuristic gets wrong and whether they cluster. Cheap now -- the
probe has the call, the coordinates and both verdicts at the point of comparison.

### Resolution (2026-08-11)
THE MECHANISM, FINALLY, AND IT IS SUPPORTED BY THREE MEASUREMENTS RATHER THAN A STORY.

Splitting the heuristic's 16 wrong answers on the game's own door calls:

  16 wrong: 14 on the boundary ring, 2 in the interior; 14 falsely OPEN, 2 falsely SHUT

Put beside the edge audit, which counts permissions over the whole ring:

  heuristic    83 ring permissions,  65% accurate,  4 rooms / 2476 steps
  door path   110 ring permissions, 100% accurate,  3 rooms /  155 steps

The heuristic permits FEWER ring cells in total, yet is falsely open 14 times on the calls the game
actually made. Both are true because its permissions are CONCENTRATED at the middle of each edge --
where doors are, and therefore where the player walks and where the game evaluates. The door path's
110 permissions are diffuse: accurate cell by cell, spread across ring cells the player has no
reason to be near.

So the heuristic's errors are PRODUCTIVE. Each false-open is a hypothesis at a plausible door,
which the planner walks to and the game answers; a wrong one costs a bump and a learned block, and
the explorer's learned-obstacle memory is built precisely to absorb that. The door path's accurate
refusals at those same cells end the search instead of generating a test, and its diffuse
permissions send the planner to ring cells that are not doors at all.

That is why 65% beats 100% here, and it needs no contradiction between them: one rule is a better
ORACLE and the other is a better HYPOTHESIS GENERATOR. The explorer is a search, and a search wants
the second.

STATUS: this is an inference across three measurements (accuracy split, permission count, planning
outcome), not a direct observation of the planner choosing a wrong goal. It is consistent with all
three and no competing account is. Claim C030 carries it with a falsifier.

CLOSING THIS ISSUE. The regression is understood, the code documents why the heuristic stays, and
the instruments (edge audit, real-exit scorer, heuristic scoring in the probe) all report every run
so a future attempt starts from numbers.
