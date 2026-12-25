---
id: 277
title: The crown of a great tree hides the hero in the Mana wood
status: fixed
symptom: Between the pond and the ruin the hero walks under a tree's crown and only an outline is left.
tags: love,stage,design
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0277: The crown of a great tree hides the hero in the Mana wood

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

0F (7,2) tiles (2.0 to 2.5,2.0). Save 52: `up:24 left:44 up:66` (`under-tree-crown.png`). The way round the pond to the steps leads
through this spot. FFA has the trunk of the great tree in the picture's first column and bare grass from the third column on.

The same tree covers a little of them at 0F (7,3) tile (3.0,3.0) (save 52: `up:60 right:70 down:90 left:120`); there they are still easy to see.
0237 is about rock and leaves out trees.

## Fixed

The old giants' crowns are no wider than their roots again and the trees stand up to a cell further off the glades (`giant` in `0f-mana-wood.stage`); all five of
them, since the others hid walked grass too. FFA's trunks and roots still show where it draws them.

Looked at with the keys above: at (2.5,2.0) of (7,2) and (3.0,3.0) of (7,3) the hero is seen whole. The two giants before the Tree's stair were looked at as places.
