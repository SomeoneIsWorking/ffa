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
The root cause was discarding facade depth before graph construction. `ffa_contours.py` now labels
horizontal components, measures 22 directed southward cliff/vine descent candidates, selects 15
shortest-path edges, and reaches 15/15 map-$00 components; room `(7,4)` reproduces 10/6, 6/4, 4/5.
`generate_ffa_world_terrain.py` packs the result into the private runtime cache without AoM, and the
running 25-room view loaded it. Vita comparison independently composes 9/9 SMDL rooms around
`M0000_07_05`.
