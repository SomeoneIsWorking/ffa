---
id: 37
title: Player freezes permanently from one save state and no input recovers it
status: resolved
symptom: From ffa.state the explorer takes 171 steps then the player never moves again over 60k frames
tags: state
created: 2026-08-11
updated: 2026-08-11
---

From scratch/saves/ffa.state, the explorer takes 171 steps and then the player never moves again — verified over 60,000 frames. All four directions are cycled, A and START are pulsed on a slow repeat (2400+ presses), and the position stays at map $0e (1,0), around (56,88).

WHAT IS RULED OUT:
- Input plumbing. The joypad byte visibly changes ($01/$02/$04/$08) across the run, and the same explorer takes 3905 steps from scratch/saves/dx.state.
- The route finder. It froze identically under greedy heading selection and under BFS.
- A dialog that parks the player. The object stays IN the world (not at the (248,0) park position) the whole time, and A/START do not clear it.
- Room-transition scroll. scroll_direction is 0.

WHAT IS NOT RULED OUT, and where to look next: the player may be dead, in a menu that keeps the object live, in a scripted state that ignores movement, or standing on a tile whose script has not completed. wMainGameState / wMainGameStateFlags are already bound in the state view and are the obvious first read — dump them across the freeze. `ffa --trace runMainInputHandler` or a trace on the movement dispatcher (bank00:$06fc) would show whether the game reaches the movement code at all, which splits "input ignored upstream" from "movement attempted and refused".

WHY IT MATTERS BEYOND THE EXPLORER: this save state is one of two used for manual checks, so anything driven from it silently gets a much smaller sample than it appears to. The harvest from it looks like coverage and is 3 rooms.

### Note (2026-08-11)
DIAGNOSED, not yet fixed. Three measurements, all from the running game.

1. THE PLAYER IS AT x=0. Not the (56,88) first reported — that was an earlier build. It is at map $0e room (1,1), position (0,88): hard against the LEFT edge of the screen. It walked into the map boundary and stopped there.

2. wMainGameState CHANGES FROM $00 TO $0f. It is $00 two frames after the state loads and $0f once the freeze has set in. That is the mechanism: bank00:$1d20 reads it, does `cp A,$00 / ret NZ`, and returns early for anything that is not zero — so player-side per-frame work is gated off wholesale whenever mainState is non-zero. Whatever $0f is, the player is not being updated in it.

3. THE MOVEMENT DISPATCHER STILL RUNS, BUT NOT FOR THE PLAYER. A trace at bank00:$06fc records 1086 hits during the freeze, with HL = $c270 and $c280 — object slots 7 and 8. The player is slot 4, i.e. $c240, and never appears. So input is not being ignored downstream; the player's movement routine is simply never called.

WHAT SETS $0f IS STILL UNKNOWN. bank01_player.asm has ~10 writers of wMainGameState; the two traced ($4a59, $4c4f) are never reached in this run, and no `ld A,$0f` immediately precedes any of them, so it is written from a computed value or from another bank. The way to find it: `ffa --trace` each remaining writer, or watch the value and break on change.

LIKELY SHAPE, to be confirmed rather than assumed: walking into the map edge put the game into a transition/scripted state that cannot complete because there is no room that way, and nothing in normal input clears it. That would make it a genuine edge-of-map trap rather than anything the explorer did wrong — the explorer only found it because it walks further than a random walk does.

PRACTICAL CONSEQUENCE, unchanged and worth repeating: ffa.state is one of two save states used for manual checks, and anything driven from it stops producing evidence after ~171 steps while still looking like a run.

### Note (2026-08-11)
NEGATIVE RESULT, and it points at the tool rather than the routine.

Every one of the 33 `ld [wMainGameState], A` sites in the disassembly was traced during a run that reaches the freeze — 20 in banks 00/01, 11 in bank 02. NONE of them executes. Denominator: 3000 frames from ffa.state, which is well past the point where wMainGameState has already become $0f (it is $00 at frame 2 and $0f by frame 4000).

So the value is not written by any instruction a grep for the symbol can find. That is the SAME failure mode as claim C026's rLY enumeration one level up: `grep wMainGameState` finds the direct stores and misses everything else — a write through HL/DE, a `ld [$c0a0], A` written as a literal, a fillMemory/copy that spans the address, or a write from a bank whose disassembly labels it differently.

CAVEAT ON THE METHOD JUST USED, so it is not over-trusted: `--trace` matches on PC alone and $4000-$7fff is bank-switched, so a bank-01 address and a bank-02 address at the same offset are indistinguishable to it. That WEAKENS a positive (a hit would not say which bank) but not this negative — zero hits means no bank executed those addresses at all.

THE RIGHT TOOL IS A WRITE WATCHPOINT, not more execution tracing. SameBoy exposes GB_set_write_memory_callback (third_party/SameBoy/Core/memory.h), which would report the PC that wrote $c0a0 the moment it changes and end this in one run. That is a small addition to src/probe/, read-only in the same sense trace_points is, and it generalises: "who wrote this address" is a question this project will keep asking.

Until then #37 stands as: the freeze mechanism is understood (mainState $0f gates the player's update off at bank00:$1d20), the trigger is understood (walking into the left map edge at x=0), and only the writer is unidentified.

### Note (2026-08-11)
CORRECTION — MY PREVIOUS NOTE ON THIS ISSUE WAS WRONG, AND WRONG BECAUSE I HID THE TOOL'S REFUSAL FROM MYSELF.

That note said "every one of the 33 `ld [wMainGameState], A` sites was traced and NONE executes". False. The trace never ran. The command built its arguments as `--trace \$$a` inside an `eval`, so `$4a93` was expanded by the shell as positional parameter `$4` (empty) followed by `a93` — the tool received `--trace a93`. It correctly REFUSED that as neither a symbol nor a $hex address and said so on stderr as `[trace:error]`... and my grep pattern was `^\[trace\] `, with the trailing space, which does not match `[trace:error]`. So the instrument behaved exactly as designed, printed the refusal, and I filtered it out and read the resulting silence as a finding.

Two lessons, and the second is the one worth keeping. First: never build addresses starting with `$` through `eval`. Second, and general: A GREP THAT SELECTS SUCCESS LINES WILL TURN A REFUSAL INTO A NEGATIVE RESULT. The tool's careful "I refuse, here is why" was defeated by the reader, not by the tool. When filtering instrument output, match the channel (`[trace`) not the success form (`[trace] `).

THE ACTUAL ANSWER, from the write watchpoint (`--watch wMainGameState`), in one run:

    wMainGameState @$c0a0: $00 -> $0f  by PC~$485f

$485c is inside `windowMenuStartSpecial` (bank02:$4852), which does `ld A,$0f / ld [wMainGameState],A`. So **mainState $0f is "the START menu is open"**, and bank00:$1d20's `cp A,$00 / ret NZ` gates all player-side per-frame work behind it. The player cannot move while the menu is up. That is the freeze.

The explorer's own unstick was pressing START. It opened the menu, then pressed A inside it. B is now in the rotation to cancel out.

STILL NOT FIXED, and measured rather than assumed: adding B did not change ffa.state (still 171 steps), and REMOVING START made dx.state strictly worse (3905 steps -> 0), so something there needs START. So the menu explains the mechanism and is not the whole trigger — ffa.state freezes before any unstick press fires. Next: `--watch` the player's own object bytes ($c240-$c24f) across the freeze to see what stops changing first, which is the same trick that worked here.

### Note (2026-08-11)
ROOT CAUSE, and it is the explorer's own pathing heuristic — not the game, not a menu, not a disabled update. Two of my earlier notes on this issue are wrong and are corrected here.

WHAT THE WATCHPOINT SHOWS, over 8000 frames from ffa.state:
- The player's x ($c245) is written 7810 times — essentially every frame — and changes value 178 times, ending $08 -> $04 -> $00 by PC~$09a7. It then never changes again.
- y ($c244) likewise stops.
- wMainGameState ends at $00, having changed 316 times. NORMAL. Not $0f.

CORRECTION 1: "mainState $0f gates the player's update off" is not this freeze. $0f (the START menu, windowMenuStartSpecial) does gate player work at bank00:$1d20 and that reading stands on its own, but it is a transient here — by the time the player is stuck, mainState is $00.

CORRECTION 2: "the movement dispatcher runs but never for the player" is wrong. It was drawn from three tail lines of a novelty-capped trace. The player object is written every single frame; the update runs fine.

WHAT ACTUALLY HAPPENS: the player ends at x=0, the extreme left of the screen, and cannot leave. At x=0 the coordinate chain gives E = (0>>3)-1 = -1, which getRoomMetaTileAttributes clamps (bit 7 set, so to the NEAR edge) to column 0 — the boundary wall column. The player is standing INSIDE the wall column, so every direction tests a wall cell and nothing moves.

It got there because of a heuristic I wrote: src/probe/explorer.cpp treats kDoorDependent cells as walkable when they are on the outer ring, on the reasoning that doors live at room edges. That is true of doorways and false of the rest of the boundary, so BFS happily routes the player into the wall and then has nowhere to go.

THE FIX is in the explorer, not the game: the outer ring should only be optimistic where a door plausibly is (the middle of an edge, or a cell the game has actually let the player pass), and the explorer should treat "I am on the boundary ring" as a state to step inward out of. Worth noting the irony — this is the door path being unread biting through a workaround for the door path being unread.

STILL UNEXPLAINED and worth one more look: why the player cannot step back EAST out of column 0. Moving east from x=0 gives E=0, still the wall column, which would explain it — if so the player is genuinely trapped by the game's own rule and only prevention works, not recovery.

### Resolution (2026-08-11)
ROOT CAUSE, two of them, both in the explorer and neither in the game.

1. Explorer::plan() computed the start cell as e = (x>>3)-1, which is -1 at x=0, and a negative
   guard returned kNone there. So at the left boundary the planner never ran and no button was
   pressed at all -- the "freeze" was the explorer declining to play. It clamps now, as the game
   itself does in getRoomMetaTileAttributes (bank00:$16af).

2. The BFS loop named its expanding cell cd/ce, shadowing the start cell of the same name, so
   first_step[] compared cur against itself, was always true, and every cell recorded the direction
   it happened to be reached by rather than inheriting the first step of the route to it. Routes
   were one step long; the planner searched the room and then ignored the result.

Separately, the unstick rotation pressed START while the player was in the world, which opens
windowMenuStartSpecial (bank02:$4852); bank00:$1d20 gates player-side per-frame work behind
wMainGameState being $00, so the button meant to end a stall caused one. START is now pressed only
when there is no player object -- title/save screens, where dx.state starts and where it is the
only button that advances anything. Dropping START outright was tried and is WRONG: dx.state then
parks for 19,990 of 20,000 frames and takes 0 steps.

Measured over 20,000 frames, c348e7b -> ba7c25f:
  ffa.state   3 rooms /  171 steps  ->  4 rooms / 2476 steps
  dx.state    3 rooms / 1723 steps  ->  3 rooms / 2217 steps

DEAD END for the next session: "the game freezes the player" was wrong and cost two rounds.
--watch on wMainGameState showed the byte at $00 and the player object written 7810 times in 8000
frames, i.e. the game was running fine and accepting input the whole time. When an autonomous
driver looks stuck, instrument the DRIVER before the game.
