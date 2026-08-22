---
id: C077
kind: claim
status: holds
created: 2026-08-22
tags: render,performance,cache
depends: src/app/live_geometry_cache.cpp#LiveGeometryCache::matches, src/render/diorama_terrain_updates.cpp#Diorama::update_world_chunk_visuals
---

## Claim

Animated background pixel frames are a resident-texture update, not a connected-world geometry change

## Evidence

The identical 300-frame DX gameplay replay from native-dx.state printed the 25/25 stream construction roughly 100 times before the lifetime split and once after it. Average frame work changed from 37.87 ms (103/301 over 16.74 ms) to 4.64 ms (2/301 over, startup maximum 257.99 ms) in the final clean rebuild. Cell art and palette remain mesh keys; only atlas pixel bytes moved to a texture-only upload.

## What would falsify it

An atlas-only animation causes a RoomMesh cache miss or connected-world rebuild, the active tile animation freezes, or the same bounded replay again sustains work above 16.74 ms without another identified cause.
