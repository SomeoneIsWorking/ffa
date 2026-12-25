---
id: 276
title: Palms cut the hero to pieces
status: fixed
symptom: Beside a grove of palms fronds are drawn over and under the hero at once, which leaves loose bits of them on the leaves.
tags: love,render,stage
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0276: Palms cut the hero to pieces

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

The palm island, 00 (3,14) and (3,15).

- Save 44: `left:60 down:70 right:90` ends at (8.9,1.0) of (3,15): hair, a bit of the feet and a bit of outline, with leaves between them
  (`palms-cut.png`). At x 8.6 already so (`down:70 right:36`). A weapon swung there shows as a speck as well.
- Save 44: `left:60` ends at (6.0,4.5) of (3,14), just beside the cave's mouth where the save starts: the left half is lost in the palm
  (`palms-cut-cave.png`).

FFA has single small palms there and draws the hero over them.

## Fixed

A palm is now as small as FFA's, one to a tile: its crown keeps over its own cell and its trunk is shorter and leans less (`love/render/stage_grove.lua`).

Looked at with both sets of keys: at (8.9,1.0) a frond's tip crosses the hero's leg, beside the cave's mouth the palm covers a little of his left arm, and nothing cuts
him apart. Also seen: the palace's avenue on map $00 and the palms of Jadd.
