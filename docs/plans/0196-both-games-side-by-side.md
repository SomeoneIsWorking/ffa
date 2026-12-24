---
id: 196
title: Both games side by side, from New Game to The End
status: active
created: 2026-12-24
state_items: S005, S010
---

# 0196: Both games side by side, from New Game to The End

The user (2026-12-24): "make something where we can see both games side by side from start to end, like an app with a time slider, ofc the
games play differently due to geometry changes so we'd do something like they sync at some places, just to see the whole game compared.
Ofc I mean when you can script the whole game."

The user (the same day): "for puzzles, you can try looking at existing scripted runs of the base game but ofc the run needs to be
glitchless".

## Shape

1. **The original plays itself** from somebody's key recording: prieR57's "Warpless" run for the USA cartridge
   (https://tasvideos.org/10461S, CC BY 2.0), fed frame by frame to the user's own ROM in SameBoy (`ffa-original-film`,
   `tools/film_original.py`). It uses no warp or wall glitch; it saves and reloads four times to get off running floors and to pass a
   Chocobo, and takes some blows on purpose. It stays in step to the ending with an offset of -252 frames and one frame less after each
   reload.
2. **Ours is played by the scripted player** inside the shipping App in a hidden window (`tools/film_story.py`, `tools/story/film.lua`),
   a film and a save for each chapter, so a chapter that stops can be filmed again.
3. Both write down each room entered and each story flag set. `tools/compare_games.py` finds the longest common order of these moments.
   Between two of them each side runs at its own pace, and the one that is done first waits on its last picture.
4. **The viewer** is a page (`env-assets/compare/index.html`, opened in a browser): original left, ours right, one slider over the whole
   game with its chapters marked, play, pause, 1x to 8x, last and next moment, a list of chapters, and waiting or stretching time.

## Limits

- Films hold the game's pictures: they stay on this PC (`env-assets/compare/`, ignored by git) and are made from the user's ROM.
- Where the scripted player was healed, the page says so.
- No sound yet.

## State

The original is filmed to its end. Our film waits for one run without a stop.
