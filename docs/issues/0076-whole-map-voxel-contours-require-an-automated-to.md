---
id: 76
title: Whole-map voxel contours require an automated topology source
status: resolved
symptom: Only five connected map 00 cliff contours have voxel supports; the rest of the overworld remains flat.
tags: terrain,cliff,voxel,world-map,automation,aom
created: 2026-08-24
updated: 2026-08-24
---

## Root cause

Map-space terrain topology has only been authored for five contours. The runtime can clip a global support across room seams, but there is no whole-map authoring instrument that emits those supports.

## Source decision

Use Adventures of Mana M0000 collision only as an offline authoring oracle. Generated topology stays in the gitignored private cache; normal play remains FFA-only and keeps committed FFA room art/traversal overlays. AoM content is never committed.

FFA also admits a separate derivation: relative elevation can be accumulated by counting oriented cliff-tile runs. The ROM lacks an explicit height field, but that does not make inference impossible. Keep source import separate from topology generation so this backend can be implemented independently.

## Denominators required

Report archive entries scanned/matched, rooms decoded, triangles examined/accepted, levels emitted, occupied voxel cells, supports emitted, and all 16x16 FFA rooms covered. A selftest must show both accepted and rejected collision triangles.

### Resolution (2026-08-24)
Implemented the whole-map instrument from FFA itself. The default launcher decodes 256/256 connected
map-$00 rooms, solves 15/15 relative contour components, and writes only the provenance-specific
gitignored `data/generated/ffa-terrain/00-map.terrain`. It retains eight stable committed supports,
adds 14 losslessly packed caps, and carries 230 original FFA facade cells in 90 room-local strips.
Generated caps use `closure=facades`; the C++ loader rejects overlapping strip ownership and loads 19
derived terrain chunks plus committed exact overlays. AoM/Vita output is diagnostic-only under
`scratch/` and cannot target the FFA runtime root. C097 records the current contract and denominator.
