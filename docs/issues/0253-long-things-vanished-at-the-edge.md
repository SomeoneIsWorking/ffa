---
id: 253
title: Long things vanished at the picture's edge
status: fixed
created: 2026-12-25
state_items: S005
---

# 0253: Long things vanished at the picture's edge

Found by laying map `$01` beside the original (plan 0196): room (1,7), the east half of the Kraken's bridge, showed the bridge's shadow and no
bridge. A place is built and drawn in chunks of 8 by 8 cells, and a chunk is left out once its box is out of the picture. The bridge belongs to
the chunk of its west end, whose box ended there, so the hero crossed its east half on nothing. Clouds, sails, peaks and crags reached up to 4.5
cells out of their chunks in 27 places and could go the same way.

A chunk's box now takes in the length of what stands in it before it is built, and every vertex of it once it is (`hold` in
`love/render/stage_geometry.lua`). `love/app/stage_story_selftest.lua` checks the bridge.
