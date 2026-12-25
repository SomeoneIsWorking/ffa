---
id: 255
title: The Mana Tree looked like claws, and its wood was hollow stumps
status: open
created: 2026-12-25
state_items: S005
---

# 0255: The Mana Tree looked like claws, and its wood was hollow stumps

"Mana tree looks a bit bad" (the user, of the teaser). Its roots were separate spikes stuck to a trunk with dark slots in it, and its crown
hid most of the trunk. FFA's room `0F(5,0)` shows a bundle of pillars, light in the west and dark in the east, black between them, and each
pillar bends into a long root.

Done: `love/render/stage_giants.lua` builds the trunk from such pillars with FFA's own pictures of them; the tree is taller and its crown hangs
back, so the trunk is seen.

Next:
- The other giants. "I don't think these are normal" (the user, with the two hollow broken trunks by the stair circled). FFA draws them as
  living trees whose trunks go up out of the picture, so the stage's decision to break them off is wrong. They want whole trunks of the same
  pillars, without hiding the paths: perhaps a trunk that fades or is cut off by the picture's top, and a crown high out of view.
- "Check AoM too" (the user): see how Adventures of Mana has the Tree and its wood. Our pictures of its rooms have none for `0F(5,0)`:
  find the room in its data (`tools/compare/aom_rooms.py`), and look only.
- The pale pillars' picture shows brick-like bands on the curved roots; the two middle roots should join in an arch as FFA's do.
- Then film `tree` again (`tools/film_teaser.py`, wide and tall) and cut both teasers (`env-assets/teaser/tools/one.sh wide landscape`,
  `one.sh tall portrait`; the wide one of 2026-12-25 has the right music and the old tree, the tall one still has the wrong music). Nothing
  is uploaded before the user says so.
