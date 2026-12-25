---
id: 273
title: More open ground where the rock in front hides the hero and creatures
status: open
symptom: In five places that 0237 does not list, a hero on open ground shows only as an outline or a head, and creatures vanish.
tags: love,stage,design
created: 2026-12-26
updated: 2026-12-26
state-items: S005
---

# 0273: More open ground where the rock in front hides the hero and creatures

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-second-half/` (not in git).

None of these rooms is in the list left in 0237. FFA's own rooms show bare ground there, or the edge of a rock the figure is drawn over.

| place | save and keys | seen |
|---|---|---|
| 00 (15,0) tile (8.9,5.5), beside the Chocobot's shore | 43: `down:20 left:44 up:30 wait:30 z wait:60 z wait:60 z wait:200 right:80` | hair and an outline; also at (7.9,6.0) after `down:8 left:16` (`behind-rock-chocobot-shore.png`). A creature there is a few loose pixels and has no outline (`behind-rock-creature.png`) |
| 00 (4,0) tile (5.9,7.0), the northern coast | 27: `right:200 right:200 down:100 right:100` | an outline only; so too at (2.0,7.0) before the last word (`behind-rock-coast-east.png`) |
| 00 (3,0) tile (9.0,6.0), the same coast | 27: `down:60 left:60` | an outline only (`behind-rock-coast.png`) |
| 01 (7,0) tile (8.9,6.0), before the volcano's caves | 42: `down:30 right:70 up:60 right:40 up:60` | hair only, and hardly an outline (`behind-rock-volcano.png`) |
| 01 (7,5) tile (7.5,7.0), the path of the shrine | 51: `down:60 left:60 up:90 right:120`, or `right:30` for (7.9,7.0) | covered from the chest down (`behind-rock-shrine.png`) |

The shore of (15,0) is the worst: it is the straight way from the boss's cave, and what attacks there is not seen.

2026-12-26: outdoors, creatures and people that something hides now show as an outline, as the hero does. The ground itself is being reshaped.
