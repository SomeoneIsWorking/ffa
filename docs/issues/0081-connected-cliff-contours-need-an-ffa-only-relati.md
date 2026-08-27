---
id: 81
title: Connected cliff contours need an FFA-only relative-height solver
status: resolved
symptom: The connected source map visibly separates terraces, but the terrain pipeline still imports AoM heights or uses authored levels
tags: terrain,contour,ffa,geometry,world-map
state_items: S005
created: 2026-08-26
updated: 2026-08-26
---

Claim C090's region test treated the map as non-cliff cell connectivity and concluded region labelling was undefined. The connected map exposes a different graph: cliff facade runs are directed barriers, not ordinary cells to remove and then flood around. Test whether oriented facade/corner/end tiles yield a cycle-consistent signed contour graph. First render the detected edges over the trusted connected map; only then emit levels into the shipping terrain format.

### Resolution (2026-08-26)
The root cause was discarding facade depth before graph construction. The shipping
`CliffEmbeddingLibrary` now labels all 15 horizontal components, derives 22 directed cliff/vine
relations, rejects cycles/orphans, and retains complete facade runs. Pictured depth remains a
diagnostic because it is not metric. A validated authored table supplies one height for each of the
14 elevated global components; the runtime loads no generated terrain cache. The exact AoM atlas
maps 256/256 FFA rooms, and its height validator confirms all 14 authored values after clipping each
reference room state to the cell that owns it.
