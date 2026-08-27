---
id: C099
kind: claim
status: falsified
created: 2026-08-27
tags: terrain,ffa,product
depends: src/app/scene_assets.cpp#SceneAssets::load, src/world/room_scenes.cpp#RoomSceneLibrary::load, src/world/room_patterns.cpp#synthesize_room_scene
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:20
falsified_on: 2026-08-27
---

## Claim

The product connected world keeps every decoded FFA metatile on one source plane and promotes only shallow map-seam-aware semantic contour starts

## Evidence

SceneAssets loads room scenes without TerrainLayout; run.sh does not generate terrain. Focused tests prove normal room loading has zero terrain layouts and repeated cliff/vine rows do not become repeated walls. Real DX/Vulkan renders of map `$00` rooms (7,4) and (5,6) streamed 25/25 chunks; (7,4) retained its three grass contours and rock field with 3 standing objects, no tall towers, and no holes.

## What would falsify it

A normal launch loads any TerrainLayout, a contour raises horizontal product elevation, a repeated projected facade row becomes another standing wall, a contour resets at a room seam, or a real connected-world render shows a hole/tower absent from the FFA source picture

## Re-confirmed 2026-08-27

Commit e6827ce passed the complete verifier: format, structure, every Python instrument selftest, 25/25 CTest, 16/16 app selftests, and clang-tidy. The default launcher then rendered real DX/Vulkan map `$00` room (7,4), streamed 25/25 chunks, loaded no terrain topology or Vita input, and reported 3 shallow standing contour objects. Oblique and top-down captures preserve the three grass contours, vines, and rock field without holes or towers.

## FALSIFIED 2026-08-27

The user's runtime observation shows that the one-plane product contract flattened the cliffs. Preserving the source footprint is necessary but insufficient. The replacement derives one ordinal plateau graph across the whole map and stretches each complete cliff picture between its endpoint ranks; it does not return to metric pictured-depth accumulation or room-local inference.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
