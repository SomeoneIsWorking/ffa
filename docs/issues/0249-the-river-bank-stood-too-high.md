---
id: 249
title: The meadow left of the river stood higher than FFA means it to
status: fixed
created: 2026-12-24
state_items: S005
---

# 0249: The meadow left of the river stood higher than FFA means it to

The user, on map `$00` rooms (7,5) to (8,6): "I don't think it's supposed to be higher". It was not. The length of each vine had been taken for the
height of its cliff, which put the two banks of one river two levels apart and needed slopes to join them.

- Adventures of Mana has the river and both its banks on one level, and so do we now. Only the wood's southern edge keeps its low bank.
- A vine may be drawn longer or shorter than its cliff is high: `climb vine ... tiles=N depth=N` (`data/diorama/stages/README.md`).
- **Heights come from Adventures of Mana first** (the user's word: "It should be more reliable for heights because it has heights"), FFA's picture
  second. `climb slope` stays: FFA has places that are meant as slopes.
- The river's bends showed brown holes, since the piece a rounded corner cuts off was only drawn at angled cells, and a bend next to a cut cliff
  stayed square. Both are mended (`love/render/stage_bends.lua`, `love/render/stage_geometry.lua`).
- The whole of map `$00` was then held against the remake's floors, cell by cell. One more place differed: the north-eastern island climbed from 1 to
  4 to meet the north-western shore over the edge of the round world. It is flat now, the shore begins level with it, and the slope lies inland on
  the shore (x 9-13), where the remake has one. South of the last hut the beach still rises to the island: the remake lifts the whole south-east
  instead.
