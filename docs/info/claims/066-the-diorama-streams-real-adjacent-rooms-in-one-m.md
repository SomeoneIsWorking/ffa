---
id: C066
kind: claim
status: holds
created: 2026-08-21
tags: render,world,camera
depends: src/app/connected_world.cpp#build_connected_world, src/app/live_scene.cpp#build_live_scene, src/app/rom_room_scene.cpp#build_rom_room_scene, src/render/camera_rig.cpp#CameraRig::solve
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:41:59
---

## Claim

The diorama streams real adjacent rooms in one map coordinate system: the active room is live, neighbors retain their own ROM/DX art and palettes, and same-map room crossings do not reset the camera.

## Evidence

Unit tests cover center/edge/small-map stream bounds and same-map camera continuity. A real --dx --rom-room 0:5,6 render reported 25 of 25 chunks and scratch/screenshots/connected-rom.png visibly has adjoining terrain on every room edge with independent palette regions.

## What would falsify it

An adjacent room differs from its standalone ROM render, an empty seam appears at a real room boundary, or crossing rooms on one map resets the camera target.

## Re-confirmed 2026-08-21

The full project verifier passed 17/17 CTest plus selftest, clang-format, clang-tidy, and structure on 2026-08-21; default ./run.sh --frames 2 stayed in the diorama through non-map presentation state; real map $00 (5,6) rendered 25/25 connected chunks.

## Re-confirmed 2026-08-21

Reconfirmed by real 1024x576 Vulkan renders of map 00 room (5,6): both shadow-on and shadow-off runs streamed 25 of 25 visible chunks and preserved exact continuous map-space origins; full 17/17 verification passed.

## Re-confirmed 2026-08-22

A real DX render of map 00 room 5,6 after pattern integration streamed 25 of 25 chunks in shared map coordinates; connected-world bounds tests and the full 19/19 suite pass.

## Re-confirmed 2026-08-22

A 2936-step headless enhanced replay crossed six same-map room edges, settled at map 00 room (7,5), and streamed 25 of 25 connected chunks without a camera reset or warning; the full verifier passed.

## Re-confirmed 2026-08-22

The landed 2936-step headless replay crossed six same-map edges and streamed 25 of 25 chunks without reset or warning; connected-world, camera and app tests pass.

## Re-confirmed 2026-08-22

2026-08-22: after 1f5e1fa, active-attack headless diorama streamed 25/25 visible chunks around map 00 room 10,9 and rendered successfully; connected-world assembly, ROM-room reconstruction, and camera dependencies remain unchanged.

## Re-confirmed 2026-08-22

Re-verified on the final binary: strict headless and real 300-frame gameplay runs each built 25/25 adjacent chunks around map 00 room (7,5) once, with global actor/camera origins and independent room palettes.

## Re-confirmed 2026-08-22

Post-commit headless default-launcher render streamed 25/25 real room chunks around map $00 (7,5); active actors used the active mesh and the repaired contour came from neighbor (7,6) at its map-space origin.

## Re-confirmed 2026-08-25

camera regressions preserve same-map smoothing and map-key cuts while adding Y to the same coordinate-space anchor; connected-world/app tests and the full 25/25 Clang verifier passed.

## Re-confirmed 2026-08-27

Commit e6827ce passed connected-world/app/camera tests; real DX/Vulkan renders of map `$00` rooms (7,4) and (5,6) each streamed 25/25 adjacent chunks on the shared map plane with independent neighbouring palettes and no empty seams.

## Re-confirmed 2026-08-28

The 2026-08-28 complete gate passed, and the real coordinate-locked room (7,5) Vulkan render streamed 25/25 map-/usr/bin/zsh chunks in one map coordinate system after authored global heights loaded.
