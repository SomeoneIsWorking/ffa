---
id: C084
kind: claim
status: falsified
created: 2026-08-24
tags: terrain,authoring,aom
depends: tools/generate_world_terrain.py#generate, src/app/scene_assets.cpp#SceneAssets::load
falsified_on: 2026-08-26
---

## Claim

Whole-map terrain generation uses AoM only offline and requires FFA visual evidence

## Evidence

tools/generate_world_terrain.py decoded 256/256 M0000 SCol rooms, examined 71,586 triangles, rasterized 18,408 floor/ramp triangles to the 1/4-cell voxel grid, then decoded all 256 FFA map-$00 rooms and rejected collision outside rooms carrying a shared cliff-family or vine metatile. The current pass recognizes 19 cliff metatiles plus the ROM-attribute-derived vine, rejects 131 unrelated components and 6,176 voxels in rooms without FFA facade evidence, and replaces 446 collision voxels in three complete FFA-authored topology rooms. The resulting 62,978-voxel gitignored topology loads as 147 validated room chunks. SceneAssets reads only generated .terrain text plus committed FFA overlays; it never opens AoM content.

## What would falsify it

A normal launch opens an AoM file/parser, generated support enters a room without FFA cliff/vine evidence, AoM collision survives inside a complete eight-row FFA topology override, the full topology fails C++ seam validation, or an emitted closure cannot resolve real FFA cliff/vine art.

## FALSIFIED 2026-08-26

The user selected full-world AoM matching. generate_world_terrain.py now has a full scope that retains registered M0000 collision outside FFA facade-evidence rooms; normal runtime still opens only the private generated terrain text and exact FFA rooms remain overrides.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
