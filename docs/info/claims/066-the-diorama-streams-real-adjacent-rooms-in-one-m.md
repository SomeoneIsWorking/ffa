---
id: C066
kind: claim
status: holds
created: 2026-08-21
tags: render,world,camera
depends: src/app/connected_world.cpp#build_connected_world, src/app/rom_room_scene.cpp#build_rom_room_scene, src/render/diorama.cpp#Diorama, src/render/camera_rig.cpp#CameraRig
reconfirmed: 2026-08-21
verified_at: 2026-08-21 13:32:45
---

## Claim

The diorama streams real adjacent rooms in one map coordinate system: the active room is live, neighbors retain their own ROM/DX art and palettes, and same-map room crossings do not reset the camera.

## Evidence

Unit tests cover center/edge/small-map stream bounds and same-map camera continuity. A real --dx --rom-room 0:5,6 render reported 25 of 25 chunks and scratch/screenshots/connected-rom.png visibly has adjoining terrain on every room edge with independent palette regions.

## What would falsify it

An adjacent room differs from its standalone ROM render, an empty seam appears at a real room boundary, or crossing rooms on one map resets the camera target.

## Re-confirmed 2026-08-21

Full scripts/verify.sh passed 17/17 CTest plus selftest, clang-format, clang-tidy, and structure on 2026-08-21; default ./run.sh --frames 2 stayed in the diorama through non-map presentation state; real map $00 (5,6) rendered 25/25 connected chunks.
