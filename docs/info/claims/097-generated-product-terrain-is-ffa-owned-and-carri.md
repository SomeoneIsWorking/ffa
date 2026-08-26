---
id: C097
kind: claim
status: holds
created: 2026-08-27
tags: terrain,ffa,provenance
depends: tools/generate_ffa_world_terrain.py#generate, src/world/terrain_layout.cpp#TerrainLayoutLibrary::load, src/app/scene_assets.cpp#SceneAssets::load
reconfirmed: 2026-08-27
verified_at: 2026-08-27 02:25:45
---

## Claim

Generated product terrain is FFA-owned and carries source facade strips rather than inferred support boxes

## Evidence

The default launcher decoded 256/256 FFA map-00 rooms, reached 15/15 contour components, emitted 14 cap polygons plus 230 FFA facade cells in 90 room strips, and the C++ loader built 19 chunks from data/generated/ffa-terrain. The room-facade parser accepts a two-cell positive fixture and rejects an overlapping-source negative fixture; generated supports use closure=facades. A deterministic Vulkan replay loaded this cache with 2,997 image colours and no Vita input.

## What would falsify it

A default launch reads Vita/AoM-derived terrain, a generated support emits an unowned closure wall, two room-facade records can own the same FFA source cell, or the reported 256-room/15-component/230-cell denominators change without corresponding source evidence.

## Re-confirmed 2026-08-27

Full 2026-08-27 verifier passed format, structure, Python instrument selftests, 25/25 CTest, 16/16 app selftests, and all first-party clang-tidy; deterministic launcher replay loaded 19 FFA-derived chunks and streamed 25/25 visible chunks without Vita input.

## Re-confirmed 2026-08-27

Post-landing baseline: commit 98e140d contains the verified FFA-only terrain implementation; the complete gate and deterministic launcher replay remain the cited evidence.
