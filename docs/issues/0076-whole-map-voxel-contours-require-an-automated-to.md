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
Implemented an offline whole-map generator and split runtime topology from committed room overlays. The generator decodes 256/256 AoM M0000 collision rooms, samples floors/ramps to 1/4-cell voxels, gates them against decoded FFA cliff/vine evidence, rejects AoM-only geometry, preserves five exact named supports, and writes only gitignored data/generated/terrain/00-map.terrain. The C++ loader validates 218 generated room views and falls back to committed topology when absent; closure art resolves the named or nearest local FFA cliff/vine tile. Nine no-evidence rooms were rendered headlessly with zero closure/texture errors. C022 and C078 were falsified and replaced by C084/C085.
