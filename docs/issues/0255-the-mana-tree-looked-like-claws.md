---
id: 255
title: The Mana Tree looked like claws, and its wood was hollow stumps
status: fixed
created: 2026-12-25
state_items: S005
---

# 0255: The Mana Tree looked like claws, and its wood was hollow stumps

"Mana tree looks a bit bad" (the user, of the teaser). Its roots were separate spikes stuck to a trunk with dark slots in it, and its crown
hid most of the trunk. FFA's room `0F(5,0)` shows a bundle of pillars, light in the west and dark in the east, black between them, and each
pillar bends into a long root.

`love/render/stage_giants.lua` now builds every giant from such pillars with FFA's own pictures of them, the middle two with an arch between.
The Mana Tree is taller and its crown hangs back, so the trunk is seen.

"I don't think these are normal" (the user, with the two hollow broken trunks by the stair circled). They had been broken off so that no
crown would hide a path. FFA draws whole trees there, and in Adventures of Mana (`M0031`, looked at only) they are alive, with short trunks and
a crown of their own over the hedges. Ours are now the same, no crown wider than the roots under it.
