---
id: 41
title: The explorer stalls inside a script and never leaves the overworld
status: investigating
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
otherwise — and the explorer now tests exactly that (claim C033). While frozen it stops steering,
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
