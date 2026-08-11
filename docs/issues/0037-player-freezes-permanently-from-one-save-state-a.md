---
id: 37
title: Player freezes permanently from one save state and no input recovers it
status: open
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
