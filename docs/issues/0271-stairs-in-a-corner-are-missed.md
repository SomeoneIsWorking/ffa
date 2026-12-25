---
id: 271
title: Stairs in the corner of a room are missed by who walks up along the wall
status: fixed
symptom: Walking up the right wall onto the stairs, the hero goes past the step that leads out and stands inside the staircase; nothing happens.
tags: love,rooms,doors
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0271: Stairs in the corner of a room are missed by who walks up along the wall

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

0B (7,6), stairs at tile (8,1) in the upper right corner. Save 41 starts on them; `left:20 down:50` steps off, then:

| keys that follow | x on the way up | what happens |
|---|---|---|
| `right:20 up:70` | 8.0 | out by the stairs |
| `right:28 up:70` | 8.5 | out by the stairs |
| `right:33 up:70` | 8.9 | stands at (8.9,1.0), and stays there however long up is held |
| `right:60 up:70 up:40` | 8.9 | the same (`stairs-missed.png`) |

8.9 is where the right wall stops the hero, so whoever follows the wall misses the way out every time. They then stand sunk in the
staircase, head in the dark doorway and the steps drawn over the body, which looks as if they were on their way out. A step to the left
there (`wait:30 left:6 up:20`, x 8.5) does not help; they have to come down and go up again.

FFA draws one flat tile of stairs there and a wall above it. Not compared with the Game Boy game's own running rule, so it may be
FFA's; our staircase, which climbs into the wall, is what promises a way.

## Fixed 2026-12-26

Our hero stops one pixel before a wall in the east or south, off the grid of 8 pixels that FFA looks at tiles on. That pixel is made up across the way walked (`Touch.beside_wall`), for tile scripts and for spikes. From save 41 `left:20 down:50 right:60 up:70 up:40` now leads out.
