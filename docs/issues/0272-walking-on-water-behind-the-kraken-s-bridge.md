---
id: 272
title: The hero walks on the water behind the Kraken's bridge
status: fixed
symptom: One step up from the log bridge the hero stands on open water, and can walk so along the whole bridge.
tags: love,render,stage,water
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0272: The hero walks on the water behind the Kraken's bridge

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

01 (0,7) and (1,7). Save 40: `down:32 right:100 up:40` ends at (8.0,3.0) of (0,7), feet above the logs on open water (`bridge-water.png`);
`right:60` and `left:80` walk on along there. The Kraken's arm throws them there as well:
`down:32 right:150 right:62 right:40 down v wait:20 v wait:20 down v wait:20` (`bridge-water-kraken.png`), and they fight on from the water.
No splash and nothing under the feet.

FFA's bridge is one row of tiles with black above it. Guess: FFA lets a figure go up until its feet are at the upper edge of the
row, as at the wall of a room (z 1.0); our bridge is drawn no deeper than its own row, so those feet are on water.

## Fixed 2026-12-26

The stage knows the cells its level bridges lie on (`stage.decks`), and feet on a bridge's northern edge are drawn on its logs (`love/render/outdoor_place.lua`). Looked at from save 40 at both ends of `left:30` and on the bank. The fight itself was not played again.
