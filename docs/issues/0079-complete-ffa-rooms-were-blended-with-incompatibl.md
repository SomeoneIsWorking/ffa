---
id: 79
title: Complete FFA rooms were blended with incompatible AoM collision
status: resolved
symptom: A room with exact authored platforms renders duplicate floating caps, towers, or two incompatible floor plans at once
tags: terrain,geometry,aom,ffa,world-map,visual
created: 2026-08-26
updated: 2026-08-26
---

The whole-map generator treated complete eight-row FFA room topology as a sparse hint and subtracted only occupied cells at matching levels. AoM collision for a different room plan survived around those authored supports. Metatiles `$34` and `$64` were also absent from the shared cliff-family table, so facade-bearing components could be filtered incorrectly. Room (7,4) exposed the fault as three authored platforms plus residual generated caps.

### Resolution (2026-08-26)
Root cause: the generator had no ownership boundary between complete authored room topology and AoM-derived collision, so it merged different room plans; its same-level seed subtraction could not remove residual X/Z footprints and must remain level-specific to preserve valid stacks elsewhere. Fix: identify rooms with all eight authored level rows, exclude every generated voxel in those exact rooms before inserting committed supports, keep ordinary subtraction level-specific, classify `$34`/`$64` as cliff walls, and keep level-zero wall/vine art separate from borrowed elevated cap art. Real generation removed 446 AoM voxels across three exact rooms; room (7,4) now has exactly three supports totaling 20 cell², three facades, and four climbs. Top-down visual comparison matches the decoded FFA three-platform plan without duplicate caps; 25/25 Clang tests and 16/16 runtime selftests pass.
