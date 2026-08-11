---
id: 41
title: The explorer stalls inside a script and never leaves the overworld
status: open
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
