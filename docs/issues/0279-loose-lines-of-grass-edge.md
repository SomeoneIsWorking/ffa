---
id: 279
title: Loose lines of grass edge lie on flat ground on the eastern coast
status: fixed
symptom: A dashed green line draws an empty rectangle in the meadow round a fir and some rubble, and a thin dark line crosses the grass.
tags: love,render,stage
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0279: Loose lines of grass edge lie on flat ground on the eastern coast

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

00 (13,15) and (14,15), at the top of the rock south of the meadow. Save 39, `look` alone shows both (`grass-edges.png`): the rectangle right of
the middle with a second one beginning at the picture's right edge, and a thin straight line on the grass to the left. `down:24 right:100` shows both rectangles whole.

The ground inside and outside them looks level, so the edging that belongs on a step hangs there alone. Guess: a step too low to see.

## Fixed

- The rectangles were turf a level up on the rock that parts the meadow from the island over the world's edge; from the north its step is not seen. It is broken rock like the
  rest of that ridge now, and its fir and bush are gone (`00-farsoutheast.stage`).
- The thin line was the hem that closes the hair's breadth between the world's last row and what lies over its edge. It hung upright, so the sun shaded it. It lies
  nearly flat now (`Builder:hem` in `love/render/stage_geometry.lua`).

Looked at with both sets of keys: no rectangle and no line.
