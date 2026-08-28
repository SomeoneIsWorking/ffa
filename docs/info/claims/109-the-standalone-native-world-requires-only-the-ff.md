---
id: C109
kind: claim
status: holds
created: 2026-08-28
tags: native-game,hand-authored,runtime
depends: src/app/native_authored_world.cpp#NativeAuthoredWorld::create, src/app/native_authored_world.cpp#NativeAuthoredWorld::build_chunks, src/world/authored_world_geometry.cpp#AuthoredWorldGeometry::floor_below, src/world/voxel_scale.h#kWorldVoxelSize, src/app/scene_assets.cpp#SceneAssets::load
reconfirmed: 2026-08-28
verified_at: 2026-08-28 17:27:28
---

## Claim

The standalone native world requires only the FFA ROM at runtime and uses checked-in authored 3D data

## Evidence

A base-ROM-only run with `FFA_DX_IPS=/definitely/missing ./build-clang/ffa-native-world --out scratch/screenshots/native-authored-base.png --radius 1` loaded map `$00`, streamed 9 room chunks, and wrote a valid Vulkan PNG. NativeAuthoredWorld loads `data/diorama/terrain`, rooms, models, and `native-start.txt` with inferred cliff geometry disabled, so the checked-in authored files own elevation. The `ffa-native-world` link has no `ffa_gb`, SameBoy, or StateView symbols. `authored_world_geometry_tests` covers room ownership, base/support floors, climb projection, and native movement through the shared NativeWorldGeometry interface.

## What would falsify it

the native target opens an AoM archive/cache, requires the optional DX patch, or builds 3D elevation from FFA-derived cliff embedding rather than the checked-in authored terrain

## Re-confirmed 2026-08-28

Final base-ROM-only run with FFA_DX_IPS=/definitely/missing ./build-clang/ffa-native-world --out scratch/screenshots/native-authored-voxels-final.png --radius 1 loaded map $00, loaded checked-in terrain/rooms/voxels/native-start.txt with inferred cliff geometry disabled, streamed 9 room chunks, wrote a 2,360,120-byte Vulkan PNG, and nm showed no guest-runtime symbols. The 1/16-cell voxel scale is shared by authored terrain sampling and native movement.
