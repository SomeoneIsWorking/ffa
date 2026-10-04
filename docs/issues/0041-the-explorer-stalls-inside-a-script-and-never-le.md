---
id: 41
title: The explorer stalls inside a script and never leaves the overworld
status: partial
symptom: --explore under --dx from dx.state visits 2 distinct rooms in 6000-30000 frames and ends at wMainGameState $10 / flags $0e; the explorer reports 622 unstick presses, every one of them while the game held the input. Blocks any run that needs to reach another map (e.g. --stop-on-map 0e for the town).
tags: explorer,scripts,hd2d
created: 2026-08-12
updated: 2026-08-12
---

## The measurement

```
./build/ffa --dx --headless --load-state scratch/saves/dx.state --explore \
    --stop-on-map 0e --frames 6000 --harvest scratch/harvest/dx-town-hunt-0.txt
```

```
[explore] 6000 frame(s): 2 distinct room(s), 2 room change(s), 649 step(s) taken, 215 replan(s)
[explore]   not driving: 0 frame(s) player parked, 42 mid-scroll; 622 unstick press(es) to get
            out, 622 of them while the game held the input (wMainGameState != $00)
```

Final state: `wMainGameState $10`, `wMainGameStateFlags $0e` (bits 1, 2 and 3 set). A 30000-frame
run reached exactly the same place — one room east of where it started.

## What $10 is

Claim C033: a SCRIPT holds the game. `startScriptIfRequested` (bank00:$318f) fires when bit 7 of
`wWindowFlags` is set, saves the real state, writes $10, and sets bit 3 of `wMainGameStateFlags`,
which `src/memory.asm` names "used to freeze the player". It ends when the script's END opcode runs
(`scriptOpCodeEND`, $32aa) — NOT after any number of frames.

## Why this is not a timing problem

Two things were tried against it as if it were, and both are dead ends:

- **`--settle <n>`, advancing frames looking for a clean one.** $10 is not waiting for time.
- **`--settle` with an A/B pulse.** Still 600 frames of $10. Written and then deleted rather than
  shipped as a flag that reports failure. Superseded by `--stop-on-map`, which at least states its
  denominator.
- **Another `--wander-seed`, more `--frames`.** 6000 and 30000 frames land in the same room.

## What has NOT been established

WHY the script does not end. Unknown, and the next thing to measure:

- which script is running (`wScriptCommand` $d85a, the script stack, `wWindowFlags` $d874)
- whether the explorer's own A presses RE-TRIGGER it as fast as it clears
- whether it is one specific trigger in overworld room (0b,09), i.e. positional, or general

`--watch wWindowFlags` and `--watch wScriptCommand` on a short run would answer the first two.

## Consequence

The DX colour render of the town (map $0e) is blocked on this: `dx.state` sits on map $00 and no
autonomous route out of it currently exists. Under DMG, `scratch/harvest/explore-ffa.txt` did reach
$0e, so the route exists in principle — but `ffa.state` is a DMG state and cannot be loaded into
the CGB build (see issue #40).

### Note (2026-08-12)
Root cause found, and it is in the explorer, not the game.

`Explorer::step` decided "can I act?" from the player OBJECT — `p.active() && !(x==248 && y==0)`.
An overworld dialog leaves the player standing in the room, so that test answers YES all the way
through one. The planner kept steering into a text box, `still_` climbed, the stuck detector
learned the tile as a dead end, and the stats reported "0 frame(s) player parked".

The game's own gate is `wMainGameState == $00` — bank00:$1d20 runs no player-side per-frame update
otherwise — and the explorer now tests exactly that. While frozen it stops steering,
holds `still_`/`since_move_` at zero so a dialog cannot teach it that a tile is solid, and pulses
the unstick from the FIRST frozen frame instead of after a 90-frame delay.

Measured on the same 6000-frame run from dx.state, before -> after:

    distinct rooms      2    -> 4
    room changes        2    -> 4
    steps taken         649  -> 1276
    maps visited        $00  -> $00 and $07   (it left the overworld for the first time)
    frames "parked"     0 (a lie) -> 4331 frozen of 6000 (measured)

STILL OPEN: 72% of the run is frozen. Some of that is real script time (fades, scrolling) and some
is a dialog being advanced one box per 8-frame pulse. Map $0e is still not reached in 6000 frames.

### Note (2026-08-12)
Second root cause, and the big one: A HELD START BUTTON THAT NOTHING EVER RELEASED.

`Explorer::step` began each frame by releasing the four directions, A and B — but not START. The
unstick rotation presses START (it is the only button that clears the title/save-select screens, so
it cannot simply be dropped), and the game edges its input, so from the first START press onward
the pad had START permanently asserted.

Symptom this produced: from about frame 1700 the run took ZERO further steps and sat in
wMainGameState $10 for the remaining 18000 frames, always on the same screen — a text box reading
"AAAA fell..". What made it look like a game-side mystery is that the SAME dialog, saved to a state
and reloaded, cleared in 261 frames: a freshly loaded machine has an all-released pad.

Measured on 20000 frames from dx.state, before -> after releasing START:

    steps taken        1276  -> 12512
    room changes       4     -> 14
    frozen frames      19216 -> 3049   (96% -> 15%)

DEAD END, recorded so it is not retried: making --wander-seed vary --explore by breaking planner
score ties with a seeded hash. Scores take four values so ties are common, and BFS order is
DISTANCE order — `>` keeping the first-reached cell is what makes the goal stable across the
replan every 96 frames. Randomising it (whether over all cells or only over score>=2 doorway
candidates) made the explorer oscillate between two doorways and commit to neither: coverage fell
from 4 distinct rooms to 1, with steps unchanged. Route diversity would have to be a choice made
once per room ENTRY and held for the visit. The flag's help text and --stop-on-map's failure
message now say plainly that the seed barely varies --explore, instead of recommending it.

STILL OPEN: only 4 distinct rooms in 20000 frames — the explorer now moves freely but circles.

### Note (2026-08-12)
The remaining 4-room ceiling is REACHABILITY, not scoring — and there is a measurement that says so.

After the START fix the explorer moves freely (120000 frames from dx.state: 75535 steps, 78 room
changes, 15% frozen) and still sees only 4 distinct rooms, on maps $00 and $07.

The obvious suspect was the planner's goal score: a doorway to an unvisited room scores 4 and every
other doorway scores 2, so once the pocket's neighbours have all been entered the scores go flat
and there is no gradient pointing outward. That was tested by replacing the binary
`visited_rooms_.count()` with a per-room visit COUNT and grading the score by it (100 unvisited,
90 - 10*visits, floored at 20), which gives a gradient inside explored territory.

RESULT: BIT-IDENTICAL. 4 distinct rooms, 14 room changes, 12512 steps on 20000 frames, exactly as
before. A scoring change that alters no decision means the ranking is never consulted with more
than one candidate — the pocket's other exits are not being REJECTED by the score, they are not
reaching the planner as candidates at all. Reverted rather than kept, because an inert change
carrying a confident comment is worse than no change.

Where to look next, in order:
  1. `can_step` / the doorway heuristic may call the pocket's real exits unwalkable. The edge audit
     already prints how many outward steps each rule allows per room; compare that against the
     exits the map actually has.
  2. The plausible-doorway filter in plan() only treats edge cells at ce 8..11 / cd 6..9 as goals.
     An exit outside that band can never become a goal.
  3. Some exits may need something the explorer cannot do (an item, a pit it keeps falling into —
     "AAAA fell.." was the dialog it sat in).

### Note (2026-08-12)
TWO FINDINGS, and the second one only became visible because of the first.

1. `heading_` WAS BEING DESTROYED AT EXACTLY THE MOMENT IT MATTERED. The frozen branch cleared it,
   and a room transition runs with wMainGameState non-zero — so by the time the room register
   changed, the explorer no longer knew which way it had gone. Everything gated on that was dead:
   `came_from_`, the real-exit scoring, and the new per-side audit. "REAL EXITS the game itself
   performed: 0" was printed on EVERY run of this session and every earlier one, and read as a
   fact about the run rather than about the instrument. heading_ is a PLAN, not an input; it is
   kept now, and the same 40000 frames report 24 real exits, of which the door path allows 23 and
   the doorway heuristic 23. That is the first time either rule has been scored against exits the
   game actually performed.

2. THE CONFINEMENT IS THE PLANNER, NOT THE RULE, and the sides are now named. The report lists,
   per room, which sides the collision rule permits an outward step on and which sides a
   transition was actually seen through:

       map $00 room ( 6, 5)  rule opens E - N S   used E - - -   OPEN BUT NEVER TAKEN: N S
       map $00 room ( 7, 5)  rule opens E W N S   used E W - -   OPEN BUT NEVER TAKEN: N S
       map $00 room (11, 9)  rule opens E W N -   used - - N -   OPEN BUT NEVER TAKEN: E W

   Six sides the rule opens and the planner never used. The aggregate edge audit could never show
   this — 2872 permitted outward steps across 87 room-entries sounds like plenty and is perfectly
   compatible with being stuck in six rooms, because a room can have three open sides that all
   lead back and one that is the way on.

NEXT: take one of those rooms and one of those sides — (7,5) south is the obvious first — and find
out why plan() never aims there. Candidates: BFS cannot reach the ring cell because the interior
between is called solid; `learned_blocked` accumulated an entry for it; or the goal is chosen and
the walk there fails. All three are observable from a single room with --trace on plan().

CAVEAT recorded in the tool's own output: `map $00 room (0,0)` with all four sides open and no
transitions is a register artefact, not a room. bank00:$2b59 zeroes wRoomX and wRoomY during a map
load and $273f/$2743 write the new values after, so a sample landing between them reads (0,0).
Measured with --watch. A two-consecutive-samples guard was tried and did NOT remove it (the window
is longer than one frame) and it cut room changes 47 -> 28 by skipping a frame per transition, so
it was reverted rather than kept for a rationale that turned out to be wrong.

### Note (2026-08-12)
LOCALISED, with a mechanism and a measured dead end.

The `explore` debug channel now reports, per replan: how far the BFS flooded, how many moves
can_step allows, which ring cells the BFS reached per side, and how many cells per side WOULD be
goals. Room (7,5) and room (7,4) both say the same thing:

    BFS flooded 98/320 cell(s) [by (d&1,e&1): 28/80 22/80 28/80 20/80],
    can_step allows 506/1280 moves
    ring REACHED by BFS E0 W0 N4 S2   would-be GOALS E5 W7 N4 S6

So the south and east sides are never aimed at because THE BFS NEVER ARRIVES THERE — not because
their score loses. Two hypotheses killed on the spot: the room is not solid (506 of 1280 moves are
allowed) and it is not a parity sublattice (the flood is spread 28/22/28/20 across the four
(d&1, e&1) classes, not concentrated in one).

THE MECHANISM. can_step's door-dependent fallback is optimistic only in the middle of an edge:

    if (lr && !tb) return d >= 6 && d <= 9;      // horizontal: rows 6..9 only
    if (tb && !lr) return e >= 8 && e <= 11;

Room (7,4)'s west opening is at metatile rows 5-6, i.e. d around 10..13, outside that band — so
the BFS cannot WALK to a cell that plan() is now perfectly willing to aim at (the goal filter was
widened earlier; this is the other half of the same assumption, and it is still in force).

THE OBVIOUS FIX IS WORSE — A/B'd, 20000 frames from dx.state each:

    band d 6..9 / e 8..11 (current)   6 rooms, 33 room changes, 12332 steps, 17 real exits
    any non-corner ring cell           6 rooms, 22 room changes, 11116 steps, 11 real exits

Reverted. Issue #37's warning holds: optimism about the whole ring sends the planner walking into
the boundary wall, and the crude band is net positive. A real fix needs to know whether the cell
on the OTHER side of the boundary is walkable, which is information about the neighbouring room —
the planner has the ROM and could decode that room (RomData::room_grid exists now), which is the
first idea here that is not a re-tuning of a guess.

### Note (2026-08-12)
THE FAR-SIDE TEST: replacing the doorway guess with the neighbouring room, read from the ROM.

can_step's door-dependent fallback used to be "optimistic in the middle of an edge" — a doorway
sits in the middle of a WALL, which is an interior's geometry. It now asks whether the terrain
CONTINUES: decode the neighbouring room with RomData::room_grid (which only exists since this
session's C++ port), look at the metatile the step would arrive on, and be optimistic exactly when
that cell is walkable. Cached per (map, room); a room off the edge of the map decodes to nothing,
which is the right answer — there is no terrain to continue into.

MEASURED, 20000 frames from dx.state, against the two earlier variants:

    band d 6..9 / e 8..11        6 rooms,  33 room changes, 12332 steps,  17 real exits
    any non-corner ring cell     6 rooms,  22 room changes, 11116 steps,  11 real exits
    far side open (this)         6 rooms, 101 room changes, 11325 steps,  53 real exits

and at 60000 frames: 314 room changes and 164 real exits, against 87 and (before the heading fix)
0. The collision gate still passes on the same run — 1345 moves tested, 0 disagreements.

WHAT IT DID NOT DO: the room COUNT is unchanged at 6. The explorer moves through that set three
times as freely and still does not leave it. So the remaining confinement is not the doorway guess.
The per-side audit still reports (6,5) N+S, (7,5) N+S and (11,9) E+W as sides the real door path
opens and the planner never uses — and note those two rules are now different tests, so the next
step is to check those specific sides with far_side_open directly and see whether it refuses them
or whether the BFS still cannot reach them.

Kept anyway: it is a guess replaced by data, it triples transitions, it regresses nothing, and it
makes the real-exit sample large enough to be worth reading (both rules now score 164/164, which
the report already warns is uninformative — that is a fact about a sample where every exit is easy,
not a vindication).

### Note (2026-08-12)
RESOLVED, and the premise was partly wrong: the last of the confinement is TERRAIN, not the planner.

The check named at the end of the previous note — do the never-used sides get refused by
far_side_open, or does the BFS still not reach them — has an answer, now that the debug line
reports the SAME test can_step applies rather than the band it used to:

    room (7,5)  can_step lets OUT E4 W6 N4 S10   ring REACHED by BFS E0 W4 N1 S0
    room (6,5)  can_step lets OUT E6 W0 N2 S1    ring REACHED by BFS E4 W0 N1 S0
    room (11,9) can_step lets OUT E6 W2 N4 S0    ring REACHED by BFS E4 W2 N0 S0

Ten south-ring cells of (7,5) would let the player out and the BFS reaches none of them. So it is
interior connectivity — and the interior is not the rule being wrong:

    of 186 REFUSED move(s): 186 by the half-tile parity branch, 0 by a solid cell

Not one refusal is a solid cell. What bounds the flood is the 4237-of-12333 door-dependent
cells, which in an OUTDOOR room are cliff, tree and water — attr & $30 == 0 with no door behind
them. Rendering the rooms from the ROM (`dump_room.py --dx-image`, possible only since this
session) shows exactly that: room (7,5) is grass ringed by cliff with WATER across its southern
edge, and (11,9) is cliff and forest with one path east.

So the six rooms are the reachable set for a walker with no boat. Final Fantasy Adventure gates
progression on items and story events, and the explorer is not failing to find a door — there is
no door to find. The town (map $0e) is reached after events this run has not performed.

WHAT THIS ISSUE DID FIX, all measured and all kept:
  * the game's own gate (wMainGameState) instead of the player object: 1276 -> 12512 steps
  * START released, which one press had held down for the rest of the process
  * plan()'s goal filter judging a boundary by the rule, not by an interior's door geometry
  * heading_ kept through a transition, which is what made "REAL EXITS: 0" a lie on every run
  * can_step judging a boundary by whether the terrain CONTINUES, read from the neighbouring
    room in the ROM: 33 -> 101 room changes, 17 -> 53 real exits over 20000 frames

DEAD ENDS recorded above: the seeded planner tie-break (coverage 4 -> 1), the whole-ring optimism
(33 -> 22 room changes), and a two-sample room guard (did not remove the artefact and cost a frame
per transition).

CONSEQUENCE FOR ISSUE #43: map $04 room (4,0) and map $06 room (3,1) are not reachable by
exploring, and no amount of planner work will change that. They need a save state made by playing
past the story gate.

### Reopened (2026-08-12)
CORRECTION. The previous note resolved this as "the last of the confinement is TERRAIN, not the
planner". That is WRONG, and I committed it (a9aaf8b) before building anything that could
contradict it.

tools/extract/reachability.py floods the ROM's own room grids across room boundaries, no emulator
and no explorer involved. From room (11,9) of map $00:

    optimistic (attr & $30 != 0 per metatile)        760 cells, 25 rooms
    strict     (ANDed with east neighbour, both bits) 330 cells, 16 rooms

The explorer reaches SIX. That is below even the strict lower bound, so the terrain does not
explain it and the planner is still the limit. The evidence I reasoned from — room (7,5) has water
along its south edge, room (11,9) is walled — was true and did not support the conclusion: those
rooms have other sides, and the strict flood walks out through them.

WHAT I DID WRONG, so the shape is recognisable next time: I had a picture (the rendered room), a
plausible story (FFA gates progression on items), and no independent measurement. The picture was
consistent with the story and I stopped there. The tool that settles it took twenty minutes and
existed only because I went looking AFTER committing the claim.

The reachability tool is now the oracle to measure the explorer against, and it ships a --selftest
that proves the flood can be bounded and blocked — a flood that always reports everything would
have "confirmed" the wrong conclusion just as happily.

STILL OPEN, and back to where the previous note's own measurements pointed: room (7,5)'s BFS
reaches 0 of the 10 south-ring cells that can_step would let it out through, so the limit is
interior connectivity in the planner's 8-pixel grid. The 186-of-186 parity finding is the live
lead — every refusal is the half-tile branch, none is a solid cell, and the planner's node set may
simply be the wrong granularity for a rule about a 16-pixel body.

#43's prerequisite is unchanged in substance but not in reason: maps $04 and $06 are not in the
25-room optimistic flood from (11,9) either, so they are genuinely elsewhere.

### Note (2026-08-12)
THREE MORE A/Bs, all measured, none an improvement — the local-movement hypotheses are exhausted.

Baseline (far_side_open, 20000 frames from dx.state): 6 rooms, 101 room changes, 11325 steps,
53 real exits.

  D. Optimistic about half-tile parity in the PLANNER only (return true where the rule blocks on
     the parity branch):                                6 rooms, 97 changes, 51 real exits.

     This was called "the live lead" on the strength of "186 of 186 refusals are the parity
     branch, none is a solid cell". That number is real and it is IRRELEVANT: 186 is 1.5% of the
     12333 (cell, direction) pairs asked. The denominator was in the same log line and I did not
     read it. A ratio without its share of the whole is not a lead.

  E. Interior moves judged at METATILE granularity instead of per 8-pixel cell, on the theory that
     the planner's node set is the wrong size for a rule about a 16-pixel body:
                                                        6 rooms, 92 changes, 49 real exits.

  (C, kept, from the previous note: far_side_open itself — 33 -> 101 changes, 17 -> 53 exits, and
   no change to the room count either.)

WHAT THE NUMBERS ACTUALLY SAY. Of 12333 pairs asked: 7910 passable (64%), 186 blocked (1.5%),
4237 door-dependent (34%). The interior door-dependent cells are what bound the BFS flood, and in
an outdoor room those are cliff, tree and water — attr & $30 == 0 with nothing behind them. The
planner is refusing them correctly.

So the room count is not limited by which MOVES are allowed. Three separate relaxations of the
movement test changed the room count by zero. What is left is the level above: which GOAL gets
chosen, and the fact that the room graph is explored by a planner that can only see one room at a
time. reachability.py can see the whole graph — the obvious next experiment is to let the planner
use it, i.e. pick the goal from a room-level frontier rather than from the current room's ring.

### Note (2026-08-12)
STOP USING THIS A/B HARNESS FOR PLANNER CHANGES — IT CANNOT SEE THEM.

Three more variants, on top of D and E:

  F.  A room-level frontier: BFS over the ROOM graph built from RomData::room_grid, returning the
      first direction toward the nearest unvisited room, with that side scored above everything.
      Built in three escalating versions — score bonus; bonus applied to every edge cell on that
      side rather than only inside the came_from_ branch; and the side also exempted from the
      plausibility filter.
  G.  An outward step must LAND somewhere: a ring cell can be plainly passable while the far side
      is wall, so leaving is made a property of the pair rather than of the cell being left.

EVERY ONE produced a bit-identical run: 6 rooms, 101 room changes, 11325 steps, 53 real exits at
20000 frames, and 6 / 25 / 3264 at 6000. Not "similar" — identical to the digit.

The changes ARE live. frontier_dir logs real directions (from (11,9) it says east, which is exactly
the side the audit reports as never used), and G moved the refusal split from 0 solid / 186 parity
to 406 solid / 150 parity. So the planner's permissions and preferences both changed and the
TRAJECTORY did not.

WHAT THAT MEANS. The explorer's path is not being decided by plan() to any degree this metric can
see. The likely driver is the layer plan() sits inside — kMaxHold re-planning every 96 frames, the
stuck detector resetting since_move_ every 24, the unstick pulse — which together may re-issue the
same headings regardless of what the planner returns. That is a hypothesis; what is MEASURED is
that five substantive changes to permissions and goal choice moved nothing.

SO THE NEXT WORK IS NOT ANOTHER PLANNER TWEAK. It is either
  (a) an instrument that shows the heading actually sent per frame against the heading plan()
      returned, to find where the planner's answer is being discarded; or
  (b) a different outcome metric, since rooms/changes/steps demonstrably do not respond.

All five variants reverted. The tree is back at the last commit and reproduces its numbers.

### Note (2026-08-12)
THE INSTRUMENT, AND IT KILLED MY OWN HYPOTHESIS.

The previous note guessed that plan()'s answer was being discarded before it reached the buttons —
by the stuck detector, the 96-frame re-plan, or the unstick pulse. The report now says what becomes
of every heading plan() returns:

    WHAT BECAME OF EACH PLAN: 208 issued — 95 ended in a ROOM CHANGE, 58 dropped by the stuck
    detector without the player moving, 49 replaced after 96 frames in the same room, 0 had
    nothing to suggest.
      planned E=94 W=88 N=8 S=18   pressed (frames) E=5732 W=5916 N=585 S=1165
      a heading was live for 13398 of 20000 frame(s)

46% of plans END IN A ROOM CHANGE. The planner is not being ignored; it works, and a heading is
live for two thirds of all frames. The "plans are being discarded" story is wrong.

WHAT IS ACTUALLY THERE: the planner chooses EAST or WEST 182 times out of 208 and north or south
26 times. That is the bias, and it lines up exactly with the sides the per-side audit says are
never used — (6,5) N+S, (7,5) N+S — and with the per-room BFS reach, which for (7,5) was
E0 W4 N1 S0. North and south ring cells are rarely REACHED by the in-room BFS, so they are rarely
candidates, so they are rarely planned.

That is the same interior-connectivity wall as before, but now it is quantified at the level where
a fix would have to act, and the five null A/Bs are explained: none of them changed which ring
cells the BFS arrives at, so none of them changed the direction mix.

NEXT, and this time it follows from a number rather than a story: find out why the in-room BFS
reaches so few NORTH and SOUTH ring cells specifically. A vertical boundary's ring is a row of 20
cells and a horizontal one's is a column of 16, so the asymmetry is not the ring size. Suspect the
coordinate adjustment in can_step: $18c0's `inc D` and the per-direction inc/dec are applied for
all four directions, and a sign error in one axis would look exactly like this.

### Note (2026-08-12)
THE SIGN-ERROR HYPOTHESIS IS DEAD TOO. can_step now reports what it allows BY DIRECTION, over
every cell of the room, and there is no asymmetry to find:

    can_step allows 587/1280 moves (E145 W148 N139 S155)
    can_step allows 222/1280 moves (E64  W46  N58  S54)
    can_step allows 546/1280 moves (E141 W129 N146 S130)

Vertical and horizontal moves are permitted at the same rate. The previous note suspected
$18c0's `inc D` or a per-direction inc/dec sign — checked against the disassembly's own mapping
(south inc D, north dec D, east inc E, west dec E, plus the unconditional inc D) and it is
transcribed correctly, and now measured to behave symmetrically as well.

SO THE N/S RING IS UNREACHED BECAUSE OF ROOM SHAPE, not because vertical movement is refused: the
walkable region connected to where the player stands does not touch the top or bottom rows in
those rooms.

WHERE THAT LEAVES THE DISCREPANCY. reachability.py says 16-25 rooms are walk-connected and the
explorer sees 6, but those two are not measuring the same thing and the gap may be the difference
rather than a defect:

  * reachability floods at METATILE level (10x8) with a per-metatile test;
  * the planner floods at 8-PIXEL level (20x16) with the game's AND-of-two-metatiles rule and the
    half-tile parity branch.

Variant E tried metatile granularity for interior moves and changed nothing, but it kept the 20x16
NODE SET — it changed the test, not the graph. The untried experiment is a planner whose nodes are
metatiles, which is a different program rather than another knob.

HONEST STATUS: five planner variants, three hypotheses killed by measurement (plans discarded,
parity, directional sign error) and one killed earlier (terrain). What is kept from all of it: the
per-side audit, the plan-fate report, the per-direction can_step breakdown, and reachability.py —
four instruments that between them turn every future guess here into something checkable in one
run. That is the durable part; the room count is still 6.

### Note (2026-08-12) — the node set is dead too, and the room count was never measuring a tour

**THE METATILE-NODE PLANNER, THE ONE EXPERIMENT THE PREVIOUS NOTE NAMED, WAS WRITTEN AND RUN.**
`plan_metatile()` floods the room as a 10x8 metatile grid (the same node set and the same
`renders_as_floor` test `reachability.py` uses), scores ring metatiles with `far_side_open`, and
falls back to the 8-pixel `plan()` only when it has nothing. 20000 frames from `dx.state`:

|                         | 8-pixel nodes | metatile nodes |
|-------------------------|---------------|----------------|
| distinct rooms          | 6             | **6**          |
| room changes            | 101           | **83**         |
| plans ending in a room change | 95      | 78             |
| plans killed by the stuck detector | 58 | **114**        |
| planned N / S           | 8 / 18        | **65 / 21**    |
| pressed N (frames)      | 585           | **2261**       |

It is NOT another inert variant — it is the first change all session that moved the direction mix,
and it moved it exactly where the previous note predicted (north planned 8x more often, held for
4x as many frames). And coverage did not move at all: the same six rooms, and fewer room changes.
Reverted, because it is worse on every axis that is not the direction mix.

**That kills the last standing explanation.** A planner that almost never aims north and a planner
that aims north eight times as often reach the same rooms. The confinement is downstream of the
plan.

**WHAT IT ACTUALLY IS.** The room sequence had never been looked at — only its size. Pulled from
the `explore` channel and now printed by default (`THE ROUTE, AS A SHAPE`):

```
(10,9) -> (11,9) -> [warp] -> (7,4) -> (7,5) <-> (6,5) x24 -> [warp] -> (7,4) -> ... x4
```

```
THE ROUTE, AS A SHAPE: 100 transition(s) over 6 distinct room(s) — 90 between ADJACENT rooms
(the explorer walked), 10 JUMPS to a non-adjacent room (the game moved the player: a warp, a
shutter transition or a death). The most-repeated PING-PONG is $00 (6,5) <-> (7,5), 79 time(s)
— 79% of all transitions.
```

So "6 distinct rooms, 101 room changes" was **two rooms oscillating 79 times, plus 10 warps**. In
20000 frames the explorer performed about eleven transitions that were neither a bounce nor a warp.
Every A/B this session was scored on a number that could not tell a tour from a bounce.

`loadMap` (bank00:`$26dc`) fires 8 times in the run and `loadMapWithShutterEffectSequence`'s
trampoline (`$11c8`) 292 times (~36 frames of shutter per load) — so the JUMPS are real map-load
events, not sampling artefacts, and the `(0,0)` reading that precedes each one is the documented
`$2b59` zeroing window.

**THE ASYMMETRY THAT EXPLAINS THE POCKET.** `(7,4)` is only ever ENTERED by a warp and only ever
LEFT southward (`used - - - S`); `(7,5)` never once goes north into it, though the rule says the
side is open. A one-way drop into a two-room pocket accounts for the whole route, and it agrees
with `reachability.py`: `(6,5)`/`(7,4)`/`(7,5)` are in the OPTIMISTIC flood and not the strict one,
while the 16 strict rooms around `(11,9)` are on the other side of the warp entirely.

**THE INSTRUMENT DEFECT THIS EXPOSED, AND THE FIX.** `rooms_seen`/`room_changes` cannot distinguish
an oscillation from exploration, and both were the acceptance metric for five A/Bs. The explorer
now records the ordered transition list (`ExplorerStats::route`, one entry per room change, not
capped — capping would cap the interesting case) and reports adjacency, jumps and the top ping-pong
pair by default. Run against both classes, as required before trusting it:

* `dx.state` — 79% ping-pong, 10 jumps: an oscillation.
* `ffa.state` — 5 transitions over 5 distinct rooms, 20% ping-pong, 1 jump: a tour.

It shows the other answer.

**NEXT.** Not another planner variant — the planner is exonerated. The question is now about the
world: what warps the player out of `(11,9)` and into `(7,4)`, and is the strict-16 region around
`(11,9)` reachable at all before that warp fires. That is an RE question (`loadMap`'s caller and
the warp/exit table feeding it), not a search-heuristic question.

### Note (2026-08-12) — the warp is RE'd, and it is script data

The previous note's NEXT was "what warps the player out of (11,9) into (7,4)". Answered, end to
end, and recorded in the issue.

**IT IS A SCRIPT OPCODE, AND THERE IS NO EXIT TABLE.** `scriptOpCodeLoadRoom` (bank00:`$11b7`):

```
ld A,[HL+] ; ld B,A     B = script byte 0 = MAP NUMBER
ld A,[HL-] ; ld C,A     C = script byte 1 = SCENE ID
call loadMapWithShutterEffectSequence_trampoline   ; 00:$11c8, re-entered every frame
ret NZ                  ; while wScriptOpCounter != 0
```

The trampoline runs an 8-step jumptable (01:`$413c`). Step 3, `drawRoomFromMap` (01:`$4387`),
unpacks the scene id and calls `loadMap`:

```
A=C ; C=B ; E=A ; D = E & $0f ; E = swap(E) & $0f ; A=C ; call loadMap
loadMap (00:$26dc):  wRoomY <- D ($273b)      wRoomX <- E ($273f)
```

So **`sceneId = (roomX << 4) | roomY`** — which is exactly the packing the DX colour chain uses for
its page lookup, arrived at from a code path with nothing to do with colour. That is independent
corroboration of a formula this project had only one derivation for.

**MEASURED LIVE.** `--trace 00:$11b7 --trace 00:$11c8`, 20000 frames from `dx.state`:

* every hit has `HL=$d614` — ONE script instruction, re-entered 292 frames across 8 completions
  (~36 frames of shutter each), which is why `$11c8` looked like 292 events and `loadMap` like 8;
* `BC=$0074` at the trampoline — map `$00`, scene id `$74` = **room (7,4)**.

The destination predicted from the operand bytes is the destination the route-shape report observed,
four times over. The pocket is entered by a script, not by walking.

**WHAT THIS MEANS FOR THE EXPLORER, AND WHY #41 SHOULD NOT GET ANOTHER PLANNER VARIANT.** Warps live
in script operand bytes, so nothing static can enumerate the world's connections and no planner can
predict where a step will land it. `reachability.py`'s 16-25 rooms and the explorer's 6 were never
comparable numbers: the flood models walking, and the run is dominated by a script that walks the
player somewhere the flood does not connect to. The honest conclusion is that autonomous
exploration cannot be the way this project reaches arbitrary rooms — which is fine, because it no
longer needs to be: `--rom-room MAP:X,Y` builds any room's diorama straight from the ROM.

STATUS: the root cause is named and verified. #41's original symptom (the explorer does not reach
map $0e) stands, but it is no longer blocking anything, and the remaining work is not a search
heuristic.

## Partial resolution (2026-10-04) — the construct is recovered from the guest; the tool now refuses

**The construct that can hold the game for good is `scriptOpCodeEND` at bank00 `$3297`.** It restores
`wMainGameState` from `wScriptMainGameStateBackup` at `$32aa` — **but only if bit 0 of `wWindowFlags` is
clear**, because `$329a` is `bit 0,A / ret NZ`. `gameStateScript` (`$3254`), the per-frame dispatcher while
state is `$10`, clears bit 0 at `$325a` and **re-asserts it at `$325e`** every frame anything set it.
`$32a7` is the *only* writer that puts that backup back into `wMainGameState` — the script path's other two
references (`$39a7`, `$3ce6`) copy it to `wWindowMainGameStateBackup` instead — so once END returns at
`$329c`, nothing releases the game.

`--watch` caught the flicker directly: `$20 -> $21 by $3260 / $21 -> $20 by $325c`.

**Resolved by refusing loudly** with new `src/probe/script_stall.h` (`ScriptStallWatch`). The test is
deliberately **not** "the game is frozen" — **862 of 3000 frames of an ordinary run are frozen**, and
dialogs, fades and shutters advance the opcode, the pointer or the counter. It fires only when frozen
**and** `wScriptCommand`, the script pointer and bank are all unchanged **and** the player and room have not
moved, for 240 frames. On firing it releases every button, stops steering, and logs an `[explore:error]`
naming `wMainGameState`, `wScriptCommand`, the pointer/bank, `wWindowFlags` bit 0, the frame counts and the
mechanism — plus an explicit instruction to read those numbers as **what the tool did while stopped, not as
coverage**.

**Test:** `test_script_stall_watch` in `tests/autopilot_tests.cpp`, 12 discriminating cases.
**Mutations:** drop `moved`/`new_room` → 2 failures; move the threshold 240 → 8 → 3 failures
(*"`kFrames-1` repeats is not yet a stall"*).

**Honest gap, and the reason this is partial:** on a cold-boot run the construct at the end **does** progress
(`wScriptCommand` is written 166 + 33 times by `$372b`/`$3c72`), so the refusal correctly declines to cry
wolf. The `$10` deadlock could not be reached in this tree (no `dx.state`; `scratch/saves/` is empty), so
**the refusal is proven by unit test and mutation, not by a live firing.** The construct it names is
recovered from the disassembly, not yet observed. Whether the `$10` deadlock is reachable at all without a
save state past the story gate is an open question.
