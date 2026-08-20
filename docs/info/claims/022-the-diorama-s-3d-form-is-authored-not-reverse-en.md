---
id: C022
kind: claim
status: holds
created: 2026-08-07
tags: render,design
depends: src/world/metatile_shapes.cpp#parse_shape_line, src/world/diorama_mesh.cpp#build_room_mesh
reconfirmed: 2026-08-20
verified_at: 2026-08-20 21:25:42
---

## Claim

The diorama's 3D form is AUTHORED, not reverse-engineered: the ROM carries no shape information, so deriving form from passability cannot work and painting a vertical face on an extruded metatile is always a fabrication.

## Evidence

The ROM's only form-bearing data is two passability bits per metatile: blocks-land (kMaskLand/kMaskWater) and blocks-air (kMaskAir), read in src/world/rom_data.h. A tree, a cliff and a house wall all block both; a table, a pot, a bush and a boulder all block only the first. Both derivations were BUILT and rejected on the rendered evidence: (1) two heights from the air mask made a table as tall as a bed and every rock formation a staircase of separate lumps; (2) extruded boxes needed a vertical face the metatile does not contain, and neither the top-down art stretched down the side (diagonal streaks, issue #33) nor a palette gradient (flat dark slabs where rocks should be) was right. The renderer now uses every picture unmodified, flat or standing, and which one is hand-authored in data/diorama/shapes.txt.

## What would falsify it

If a per-metatile shape, height or material table is ever found in the ROM or the disassembly, this claim is wrong and placement should be derived from it instead. Also wrong if a metatile is found whose artwork genuinely depicts its own vertical face in a way the flat/standing pair cannot show.

## Re-confirmed 2026-08-20

2026-08-20: placement parser rejects both the removed voxel placement and raise=; build_room_mesh
has no source-pixel extrusion branch; all volumetric placements resolve a named .vox model.
Verified by Clang build, 10/10 CTest, ffa --selftest, and a two-frame live DX Wayland/Vulkan run.
