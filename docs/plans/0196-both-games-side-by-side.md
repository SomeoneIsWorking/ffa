---
id: 196
title: Both games side by side, from New Game to The End
status: planned
created: 2026-12-24
state_items: S005, S010
---

# 0196: Both games side by side, from New Game to The End

The user (2026-12-24): "make something where we can see both games side by side from start to end, like an app with a time slider, ofc the
games play differently due to geometry changes so we'd do something like they sync at some places, just to see the whole game compared.
Ofc I mean when you can script the whole game."

Starts when one scripted run plays our game from New Game to The End without a stop (`tools/play_story.lua`).

## Shape

1. **The original is played by the same route.** `tools/story` speaks to the game through a few questions: where am I, what is open, who is
   near, what do I carry. A second set of answers reads them from the guest's memory in SameBoy (`src/gb`), which runs the user's own ROM.
   Rooms, tiles, triggers and scripts are the same in both games, so the chapters stay one file; only steps that our geometry changed differ.
   If a glitchless key recording of the original by somebody else exists and may be used, it can play this side instead (the user's idea).
2. **Both runs are recorded** as they go: a picture ten times a second, the keys, and a line for each moment both games know: a room
   entered, a flag of the story set, a boss met and beaten, a thing received, a text shown.
3. **The moments are matched** in order; what only one game has is passed over. Between two matched moments each side runs at its own pace,
   and the one that is done first waits on its last picture, so both leave the next moment together.
4. **The viewer** (LÖVE, `tools/compare`): original left, ours right, one slider over the whole game with its chapters marked, play, pause,
   faster, step to the next moment, a list of chapters to jump to, and the choice between waiting and stretching time.

## Limits

- Recordings hold the game's pictures: they stay on this PC (`env-assets/compare/`, ignored by git) and are made from the user's ROM.
- Where the scripted player was healed or given money, the viewer says so on that side.
