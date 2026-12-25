---
id: 256
title: Nobody swung their legs while walking
status: fixed
created: 2026-12-25
state_items: S017
---

# 0256: Nobody swung their legs while walking

"Horizontal walk animation is missing" (the user, playing on the tablet).

FFA has two pictures of a walk for each direction. The hero showed the second one for the whole walk, and townspeople and monsters
kept the first unless an action asked for another.

FFA takes the picture from the place, not from a clock (00:0C0C): with Y + X in pixels, the second one shows for the middle four of every
eight, so an object at rest on the 8px grid stands. gameStateNormal 01:49F6 asks it for the hero, getNpcPose 03:425B for everyone else,
where the actions $60-$7F and $02 have pictures of their own. `PlayerRender.mid_step` and `NpcActor:step_pose` do so now.

Checked: the hero's walk to the west through Topple, filmed in the game, changes between the two pictures. Townspeople and monsters are
checked by a test over the ROM's own table only; they have not been watched yet.
