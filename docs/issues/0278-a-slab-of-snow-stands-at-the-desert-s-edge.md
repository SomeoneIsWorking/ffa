---
id: 278
title: A slab of snow with trees on it stands where the snow meets the desert
status: fixed
symptom: East of the ice cave's mouth a straight white strip one cell wide, with a dark edge and evenly spaced trees, runs between snow and rock.
tags: love,stage,design
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0278: A slab of snow with trees on it stands where the snow meets the desert

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

The right edge of 00 (13,3), seen on coming out of the ice cave. Save 37: `up:20 left:36 up:20 wait:30 z wait:40 left:80`
(`snow-strip.png`). The strip is flat, plain white and ruled straight; it stands above the snow on its left and against bare rock on its
right, so it reads as a wall somebody painted white, or a hole in the ground's picture.

FFA has nothing but rock there, with one gap at row 5 to 6 that leads east to the ammonite shore. Guess: the last column of the snow's own land,
next to the first column of the desert's.

## Fixed

The strip was a column of snowed crag (x 139, z 29 to 38), higher than the snow on one side and the rock on the other. It is now the bare crest of that rock,
uneven in height and strewn with stones, without the pines (`00-northeast.stage`). FFA draws rock there.

Looked at with the keys above and from the snow's south-eastern corner.
