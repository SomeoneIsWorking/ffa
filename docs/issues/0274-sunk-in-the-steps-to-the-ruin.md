---
id: 274
title: The hero is sunk to the hair in the steps to the ruin in the Mana wood
status: fixed
symptom: At the foot of the steps north of the pond only the hero's hair stands out of the grass, and they rise out of it as they climb.
tags: love,render,stage
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0274: The hero is sunk to the hair in the steps to the ruin in the Mana wood

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

0F (7,2), the steps at tile (4,1) on the way from Excalibur's wood to Julius. Save 52: `up:24 left:44 up:66 right:32` ends at (4.5,2.0): the
steps' upper edge is drawn over all but the hair, and no outline shows (`sunk-in-steps.png`). `up:4` (z 1.8) brings out the shoulders, `up:20` in all
(z 0.8) the whole figure (`steps-higher-up.png`).

This is the way up to the ruin. Beside the steps, at (5.5,2.0), they stand whole. Guess: a figure at the foot keeps its place behind the front
of the steps instead of before it.

## Fixed 2026-12-26

The guess was right: stairs without a cell of their own come an eighth of a cell out of the wall, and the ground at their foot began behind that. It now begins at their front, as it did for broad steps. Looked at from save 52 at z 2.0, 1.8, 1.2 and 0.8: whole.
