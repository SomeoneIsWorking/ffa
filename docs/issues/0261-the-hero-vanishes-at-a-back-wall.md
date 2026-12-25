---
id: 261
title: The hero vanishes against the back wall of a room
status: fixed
symptom: Walking along the far wall indoors, the hero is swallowed by it, wholly or but for a patch of hair, and no outline shows.
tags: love,render,rooms
created: 2026-12-25
updated: 2026-12-26
state-items: S005
---

# 0261: The hero vanishes against the back wall of a room

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

| place | save and keys | seen |
|---|---|---|
| the inn, 03 (3,0) tile (1.9,1.0) | 08: `down:60 left:60 up:90 right:100` | a few pixels of hair on the red wall (`inn-wall.png`) |
| the coffin room, 05 (3,1) tile (8.0,1.0) | 16: `down:90 right:90 up:90 left:90` | nothing but the shadow |
| Willy's cell, 04 (4,1) tile (5.5,1.0) | 01: `left:10`, read to the end, `up:80` | nothing at all (`cell-door.png`) |
| caves, 09 (2,0) and 0A (5,5) tile (3.7,1.0) | 10: `up:80`; 19: `down:90 right:90 up:90 left:90` | the wall's crystals and pieces drawn through the hero |

The cell is the worst: it is one of the first rooms of the game. Its door is drawn shut and lets the hero in when he comes a little beside the
middle, so he stands unseen behind it and does not leave; from the middle (x 5.0) he walks through.

It happens in the row nearest the wall, z 1.0. At z 1.4 and beyond the hero is whole. Likely, not yet proven: the figure stands on or just
behind the wall's face there, and `SpriteGpu:draw_behind` draws an outline only behind things 0.8 or more in front (`NEAR`).

## Fixed

It was the wall's own dressing: panelling, crystals and the door's leaves stand up to a third of a cell out of it. A figure with a wall behind
it is now drawn that far before it (`love/render/indoor_place.lua`), and the outline shows from half a unit of cover on (`NEAR`). Looked
at in the inn, the coffin room and the cave with the keys above.
