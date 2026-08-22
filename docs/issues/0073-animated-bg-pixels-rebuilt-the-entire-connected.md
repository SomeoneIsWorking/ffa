---
id: 73
title: Animated BG pixels rebuilt the entire connected world
status: resolved
symptom: Actual enhanced gameplay repeatedly streamed all 25 chunks and averaged 37.87 ms per frame even though the player remained in one room.
tags: render,performance,cache,animation,connected-world,gpu
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

`LiveGeometryCache` included the decoded BG atlas pixel buffer in the immutable `RoomMesh` key. The native two-frame tile presenter changes those pixels during ordinary animation, but `RoomMesh` stores only tile-slot UVs; the atlas bytes do not alter terrain topology. Each animation frame therefore missed the cache, rebuilt the active mesh plus 24 neighbors, destroyed every terrain GPU allocation, and uploaded the whole stream again.

Palette RGB remains a mesh input because `paint=game` model vertices bake those colours. Cell art remains an input because its tile slot, palette selector, and flips are embedded in vertices.

## Resolution

The mesh cache now keys only room/grid, cell art, palette RGB, baked AO, and authored inputs. `Diorama::update_world_chunk_visuals` compares the active room atlas with the already-streamed chunk and uploads only that texture when pixels animate; neighbors, terrain/model vertices, and shadow geometry keep their lifetime. The texture copy is owned by `render/terrain_texture_upload`, separate from world assembly.

## Evidence

The same real 300-frame Wayland/Vulkan replay from `scratch/saves/native-dx.state` previously printed the 25-chunk stream line roughly 100 times and averaged 37.87 ms (max 390.92 ms; 103/301 over 16.74 ms). After the lifetime split the final clean rebuild prints the stream line once and averages 4.64 ms (max 257.99 ms startup; 2/301 over budget). App/render/tidy/format/structure gates pass.

## What would reopen this

An atlas-only animation causes a `RoomMesh` cache miss, the connected-world stream rebuilds without a room/art/palette/AO/asset change, the active animated texture stops changing, or the same replay again exceeds the frame budget on sustained frames.
