---
id: 263
title: The hero cannot be seen on the doorstep of Wendel's great hall
status: fixed
symptom: Coming out of the hall, or loading a save made there, shows the front of the building and no hero until he walks down.
tags: love,render,stage
created: 2026-12-25
updated: 2026-12-26
state-items: S005
---

# 0263: The hero cannot be seen on the doorstep of Wendel's great hall

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

01 (1,5) tile (5.0,3.0). Seen three times: on loading save 18; after `down:8 up:20` (`wendel-door.png`, just as he goes in); and on coming out of 04 (6,3) with
`up:20 wait:60 down:40 wait:20 down:10 down:10 left:60` (`wendel-door-again.png`). Half a cell further down, at z 3.5, he stands before the dark doorway as he should;
at z 2.5 his outline shows. In between neither is drawn: close to 0261, but outdoors.

## Fixed

The doorway's dark is a flat plate and he stood just behind it. A `doorway` record now counts as a wall that figures are drawn before
(`love/world/stage_masonry.lua`, `housed`; `love/render/outdoor_place.lua`). Looked at with the keys above; going in still works.
