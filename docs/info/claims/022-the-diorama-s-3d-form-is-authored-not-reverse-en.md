---
id: C022
kind: claim
status: falsified
created: 2026-08-07
tags: render,design
depends: src/world/room_patterns.cpp#synthesize_room_scene, src/world/voxel_surface_mesh.cpp#emit_textured_vox_model
reconfirmed: 2026-08-22
verified_at: 2026-08-22 13:05:30
falsified_on: 2026-08-24
---

## Claim

The diorama's 3D form is AUTHORED, not reverse-engineered: the ROM carries no shape information, so deriving form from passability cannot work and painting a vertical face on an extruded metatile is always a fabrication.

## Evidence

The ROM's only form-bearing data is two passability bits per metatile: blocks-land
(kMaskLand/kMaskWater) and blocks-air (kMaskAir), read in src/world/rom_data.h. A tree, a cliff and a
house wall can share those bits, so they cannot determine form. The terrain classes and neighborhood
patterns are therefore authored presentation rules, not recovered game facts. Pattern placement and
exact room overrides may select explicit flat/upright planes or separately named `.vox` models;
neither collision bits nor source pixels generate model occupancy. `Tree / Cliff / Land` is one such
authored rule: it selects an upright wall plane, retains the tree metatile on its raised cap, and adds
a same-cell tree model prop.

## What would falsify it

If a per-metatile shape, height or material table is ever found in the ROM or the disassembly, this claim is wrong and placement should be derived from it instead. Also wrong if a metatile is found whose artwork genuinely depicts its own vertical face in a way the flat/standing pair cannot show.

## Re-confirmed 2026-08-22

Pattern synthesis intentionally replaces the former exact-room-only placement policy, but does not
change the claim's authority boundary: terrain classification and neighborhood composition are
authored presentation, and every occupied voxel still comes from a named `.vox`. No pixels or
collision bits create geometry.

## Re-confirmed 2026-08-20

2026-08-20: placement parser rejects both the removed voxel placement and raise=; build_room_mesh
has no source-pixel extrusion branch; all volumetric placements resolve a named .vox model.
Verified by Clang build, 10/10 CTest, ffa --selftest, and a two-frame live DX Wayland/Vulkan run.

## Re-confirmed 2026-08-20

2026-08-20: shipping SceneAssets loads exact MM-XX-YY.scene files and build_scene passes a RoomScene, never the map-wide ShapeTable. RoomSceneLibrary rejects wrong expected metatiles; build_room_mesh treats a present room scene as authoritative and leaves omitted cells flat. Tests assert both directions. Clang verifier passes 10/10 CTest plus 16/16 selftest. Map 00 rooms (5,6) and (10,9) rendered from the ROM after the change.

## Re-confirmed 2026-08-20

2026-08-20: exact RoomScene remains authoritative; omitted cells stay flat, all volume still requires a named .vox, and explicit cliff/castle faces plus depth returns exist only where the room file names them. No classifier, neighbour inference, flood fill or source-pixel extrusion path exists. Full Clang verifier passes 11/11 CTest plus 16/16 binary selftests.

## Re-confirmed 2026-08-20

2026-08-20 after ea7bcad: build_room_mesh still applies only exact RoomScene specs; append_manual_scene_finishes consumes only explicit edge/return fields, and unlisted cells remain flat. No map-wide classifier, neighbour inference, flood fill or procedural extrusion exists. Full Clang verifier passed 11/11 CTest, 16/16 selftests and both authored rooms rendered at yaw 0/30.

## Re-confirmed 2026-08-21

2026-08-21: all volume in the two authored rooms resolves named .vox assets; cliff shelves, turns, castle towers, keep and rock have reviewable .vxt sources. paint=front and top= colour occupied model surfaces only through emit_textured_vox_model; exposed-face tests prove the painter cannot create occupancy. No upright/edge/return geometry remains in either scene. Full Clang verifier passed 12/12 CTest, 16/16 binary selftests and clang-tidy; both rooms rendered from ROM/DX at yaw 35, and the no-argument launcher reached Wayland/Vulkan with the RmlUi hotkey reported.

## Re-confirmed 2026-08-21

2026-08-21 after 86e2788: named .vox assets remain the only volumetric authority; emit_textured_vox_model paints and culls occupied voxels without creating occupancy. Full Clang verifier passed 12/12 CTest, 16/16 binary selftests and clang-tidy; cliff and castle rendered from ROM/DX at yaw 35; the no-argument launcher reached Wayland/Vulkan and reported Esc/F1 RmlUi controls.

## Re-confirmed 2026-08-21

2026-08-21: the seven corrected cliff placements still resolve only named .vox assets; their forward-boundary change is offset-only authoring, paint remains surface-only, and full 13/13 CTest plus binary selftest and clang-tidy passed.

## Re-confirmed 2026-08-21

Verified 2026-08-21 after adding same-cell props: prop geometry still requires an explicit scene line and named voxel model; it does not infer occupancy, group neighbours, replace floors, or create a walk surface. Full 14/14 CTest and binary selftest passed.

## Re-confirmed 2026-08-22

Pattern placement now composes named authored voxel models from authored terrain classes and local neighborhoods; no collision bit or source pixel generates occupancy. Full verifier passed 19/19 tests, including the exact three-model tree-cliff pattern gate.

## Re-confirmed 2026-08-22

The post-fix pattern test proves the detected cliff is an explicit upright wall plane while both occupied tree volumes still resolve the named conifer model. The real radius-two render preserves the composite, and the full 19-test Clang verifier plus binary selftests passed.

## Re-confirmed 2026-08-22

Commit 3ed7823 keeps terrain classes and neighborhood composition as authored presentation rules: pattern tests prove the cliff is an explicit wall plane and every occupied tree volume still comes from a named model; all 20 tests and selftests pass.

## FALSIFIED 2026-08-24

The ROM has no explicit height table, but that does not make derivation impossible: oriented FFA cliff-tile runs encode relative elevation changes and can be counted and accumulated across map space. The claim conflated absent explicit shape data with absent inferable structure.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
