---
id: C084
kind: claim
status: holds
created: 2026-08-24
tags: terrain,authoring,aom
depends: tools/generate_world_terrain.py#generate, src/app/scene_assets.cpp#SceneAssets::load
---

## Claim

Whole-map terrain generation uses AoM only offline and requires FFA visual evidence

## Evidence

tools/generate_world_terrain.py decoded 256/256 M0000 SCol rooms, examined 71,586 triangles, rasterized 18,408 floor/ramp triangles to the 1/4-cell voxel grid, then decoded all 256 FFA map-/usr/bin/zsh rooms and rejected collision outside rooms carrying a shared cliff-family or vine metatile. The resulting gitignored topology passed the C++ seam validator as 218 room chunks; a headless nine-room negative audit found no closure in rooms without FFA facade evidence. SceneAssets reads only generated .terrain text plus committed FFA overlays; it never opens AoM content.

## What would falsify it

A normal launch opens an AoM file/parser, generated support enters a room without FFA cliff/vine evidence, the full topology fails C++ seam validation, or an emitted closure cannot resolve real FFA cliff/vine art.
