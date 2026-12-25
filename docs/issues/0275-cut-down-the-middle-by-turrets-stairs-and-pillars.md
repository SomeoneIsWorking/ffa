---
id: 275
title: Turrets, sunken stairs and pillars cut the hero down the middle
status: fixed
symptom: Pressed sideways against a castle turret, the side of stairs in a cliff or a temple pillar, the hero is half inside it.
tags: love,render,stage
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0275: Turrets, sunken stairs and pillars cut the hero down the middle

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

| place | save and keys | seen |
|---|---|---|
| Glaive's roof, 01 (1,4) tile (5.9,1.0) | 31: `up:50 right:20` | the right half is in the round turret, as an outline (`cut-by-turret.png`); whole again at z 2.0 |
| the ruins in the desert, 0E (7,7) tile (7.9,2.0) | 46: `up:60 right:70` | on the stairs down the cliff, the right half in the cliff beside them (`cut-by-stairs.png`) |
| the same ruins, 0E (5,7) tile (1.0,6.0) | 46: `up:60 down:80 left:200 left:200 left:160` | the left half behind the pillar by the stairs, and no outline (`cut-by-pillar.png`) |

The same as 0266 and 0202, which mended the houses of towns and the walls of rooms. The turrets before the castle's gate, 01 (4,6),
hardly show it: only a thin stroke of outline stands on them.

## Fixed 2026-12-26

Towers and columns count as something that rises beside the hero, and on stairs one is now drawn clear of the rock beside them. Looked at in all three places of the table: whole.
