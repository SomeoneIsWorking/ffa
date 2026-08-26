---
id: C098
kind: claim
status: falsified
created: 2026-08-27
tags: terrain,ffa,heightfield,ownership
depends: tools/generate_ffa_world_terrain.py#format_room_levels, src/world/room_patterns.cpp#synthesize_room_scene, src/world/terrain_layout_library.cpp#TerrainLayoutLibrary::load, src/world/terrain_layout.cpp#parse_room_level_row
reconfirmed: 2026-08-27
verified_at: 2026-08-27 02:49:37
falsified_on: 2026-08-27
---

## Claim

Map-00 horizontal elevation is derived once across the connected FFA map; room patterns do not infer terrain height

## Evidence

The generator partitions 20,480 cells into 15,122 numeric horizontal levels and 5,358 facade cells across 256 room views. Production fixtures prove eight-row map records load, partial records fail, exact overlays clear generated dot cells, and synthesize_room_scene leaves a tree north of a cliff at level zero.

## What would falsify it

synthesize_room_scene changes a horizontal level from local neighbors, any map horizontal cell lacks a numeric component level, a partial room-level set loads, or an exact overlay dot preserves a generated level

## Re-confirmed 2026-08-27

Commit 19f54fb passed format, structure, every instrument selftest, 25/25 CTest, 16/16 app selftests, and all first-party clang-tidy. Positive and negative production fixtures cover complete map rows, partial-row refusal, overlay dot replacement, and flat room-pattern fallback; the default Vulkan route loaded 256/256 views.

## FALSIFIED 2026-08-27

The user's runtime screenshot showed that interpreting connected source-picture contour depth as product elevation creates giant walls, floating/disconnected platforms, and holes instead of a Game Boy-like voxel map. Map-wide ownership remains required, but the authoritative product levels must be the continuous tile plane; contour depth is diagnostic evidence only.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
