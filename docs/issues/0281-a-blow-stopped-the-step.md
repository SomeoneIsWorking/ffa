---
id: 281
title: A swing begun in mid-step stopped the player dead, and a blow could miss what had just stepped into it
status: fixed
created: 2026-12-25
state_items: S017
---

# 0281: A swing begun in mid-step stopped the player dead

Found by pressing the keys of prieR57's run of the original (plan 0196, CC BY 2.0) in our own boss fights
(`tools/compare/duels.py`, `tools/story/duel.lua`):

- FFA finishes a begun step to the 8px grid while the weapon swings: all of the run's swings in boss fights end on it. Ours cut the step
  off between two tiles. `love/app/gameplay_tick.lua` now lets it run out.
- FFA moves the boss and the creatures before the player's attack (01:49D1, 01:4EA9). Ours struck first.
- FFA draws a random number at every frame (00:0074). Ours drew only when something asked.

The first Jackal now loses its health on the original's ticks until the player is touched. The fights still part later on, and that is left
so: the user does not want the original's difficulty matched tick by tick.

The step that now runs out brought the story player (`tools/play_story.lua`) right up to a tree in 02 (0,6), from where its axe also killed
the caged creature it has to freeze. It chops from half a step further back (`Skills:freeze_behind`). With that, and with the changes of
0282 to 0284, it plays all 53 chapters to The End (run again on 2026-12-26: chapters 1 to 12 before the changes of 0270 to 0279, 13 to 53 with them).
