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
