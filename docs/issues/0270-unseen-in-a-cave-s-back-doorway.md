---
id: 270
title: The hero is not seen in the back doorway of a cave room
status: fixed
symptom: In the dark doorway of the far wall the hero is gone but for a speck, or only an outline shows above the arch.
tags: love,render,rooms
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0270: The hero is not seen in the back doorway of a cave room

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

0A (0,2), the ice cave, whose north door is open. Save 36 is made in that doorway.

| tile | keys from save 36 | seen |
|---|---|---|
| (5.0,0.0) | none, just loaded | only an outline, over the top of the wall above the arch (`doorway-on-loading.png`) |
| (5.0,1.1) | `down:40 up:20 up:8` | a red speck above the arch; the doorway itself is empty and black (`doorway-unseen.png`) |
| (4.0,0.8) | `left:20 down:12` | a scrap of outline in the dark (`doorway-scraps.png`) |
| (4.0,1.0) | `down:40 up:60 down:30 left:20` | a tuft of hair and the shield's edge beside the arch (`doorway-beside.png`) |

At z 1.6 they stand whole before the dark, so they vanish for the last half cell on the way out, and stay unseen for the first cell or more on the way in.
Close to 0261 and 0263, which mended the wall and the doorsteps of houses. Guess: the arch and its dark plate are not counted as the wall
that figures are drawn before. Seen in this one room only; the other caves with this arch were not tried.

## Fixed 2026-12-26

The dark of the doorway is a plate on the wall, so whoever stands in the far row is drawn before it, and the last steps up are drawn as short ones; the wall beside the arch counts too (`love/render/indoor_place.lua`). Looked at from save 36 at (5.0,0.0), (5.0,1.1), (5.0,1.2), (4.0,0.5) and (4.0,0.8): whole each time. A castle's open far door was not looked at; it goes by the same rule.
