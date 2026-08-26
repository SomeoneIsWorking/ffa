---
id: C097
kind: claim
status: falsified
created: 2026-08-27
tags: terrain,ffa,provenance
depends: tools/generate_ffa_world_terrain.py#generate, src/world/terrain_layout_library.cpp#TerrainLayoutLibrary::load, src/app/scene_assets.cpp#SceneAssets::load
reconfirmed: 2026-08-27
verified_at: 2026-08-27 02:49:37
falsified_on: 2026-08-27
---

## Claim

Generated product terrain is FFA-owned and carries source facade strips rather than inferred support boxes

## Evidence

The default launcher decoded 256/256 FFA map-00 rooms, reached 15/15 contour components, emitted 14 cap polygons plus 230 FFA facade cells in 90 room strips, and partitioned all 20,480 map cells into 15,122 horizontal levels plus 5,358 facade cells. The C++ loader built all 256 room views from data/generated/ffa-terrain. The room-facade parser accepts a two-cell positive fixture and rejects an overlapping-source negative fixture; generated supports use closure=facades. A deterministic Vulkan render loaded this cache and streamed 25/25 visible chunks with no Vita input.

## What would falsify it

A default launch reads Vita/AoM-derived terrain, a generated support emits an unowned closure wall, two room-facade records can own the same FFA source cell, any horizontal/facade cell is omitted or doubly owned, or the reported 256-room/15-component/20,480-cell denominators change without corresponding source evidence.

## Re-confirmed 2026-08-27

Commit 19f54fb passed the complete verifier and the default launcher rebuilt 15,122 horizontal levels plus 5,358 facade cells into 256/256 FFA room views, then streamed 25/25 visible chunks with zero Vita inputs.

## FALSIFIED 2026-08-27

The user's runtime screenshot falsified loading this FFA-derived cache as product terrain: it produced giant occluding walls, disconnected platforms, and clear holes. The corrected product path does not load generated terrain at all; it keeps the connected FFA map on one source plane and uses shallow semantic contour-start forms.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
