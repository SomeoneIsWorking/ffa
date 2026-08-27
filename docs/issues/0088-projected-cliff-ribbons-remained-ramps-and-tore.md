---
id: 88
title: Projected cliff ribbons remained ramps and tore at world seams
status: resolved
symptom: Calibrated map-00 cliffs render as long walkable ramps or black slots instead of AoM-like flat caps over steep continuous rock faces
tags: terrain,aom,geometry,projection,seams,world-map
state_items: S005
created: 2026-08-28
updated: 2026-08-28
---

Affected state: S005

The global plateau graph and AoM-calibrated heights were correct, but the renderer emitted the FFA source-picture Z coordinate directly as world Z. Neighboring independently emitted cell profiles could also disagree along a shared edge. Investigate one global inverse projection and shared-edge closure; AoM stays an offline visual falsifier.

### Resolution (2026-08-28)
Root cause: CliffEmbedding supplied calibrated Y but the renderer kept source Z as world Z, so FFA's projected cliff picture became a walkable ramp; independently emitted neighboring profiles also disagreed at shared edges and exposed clear slots. Fix: invert the source projection globally as world_z=source_z+height, store east/south seam ownership in the immutable map embedding, close 319 disagreements once across room boundaries with local FFA art, and route actors/static props through the same transform. The rejected nearest-run expansion raised facade coverage but recreated tower slabs, so it was removed. Real Vulkan rooms (7,4), (7,5), and (3,3) stream 25/25 chunks with steep faces, shifted caps, and no clear profile holes.
