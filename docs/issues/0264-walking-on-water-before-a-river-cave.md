---
id: 264
title: The hero walks on the water of a river cave we invented
status: fixed
symptom: Beside the river cave of 00 (9,6) the hero walks out over the river without sinking or stopping.
tags: love,stage,water,design
created: 2026-12-25
updated: 2026-12-26
state-items: S005
---

# 0264: The hero walks on the water of a river cave we invented

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

00 (9,6) tiles (2.0 to 2.9, 3.0 to 4.0). Save 06: `down:80 left:80 up:90`, and again `down:60 left:80 up:20 left:30` (`river-cave.png`): he stands on
open water under the arch. FFA has plain grass in front of the cliff there; the arm of the river and its cave are ours, over ground that
stayed walkable.

## Fixed

The four cells of the river's arm have FFA's water picture (`clearing` in `00-east.stage`), so nobody walks there, and a figure on the
shore is drawn beside the water, never over it (`love/render/outdoor_place.lua`). Looked at with the keys above.
