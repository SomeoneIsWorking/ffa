---
id: 59
title: Live diorama rebuilt and re-uploaded static room geometry every frame
status: resolved
symptom: Diorama frame rate collapses in authored voxel rooms; the same 44,346-face room is rebuilt, uploaded, read back and logged every frame.
tags: render,performance,diorama,gpu,cache
created: 2026-08-21
updated: 2026-08-22
---

## Root cause

The live view called `build_room_mesh`, `Diorama::set_mesh`, and `Diorama::set_models` on every displayed frame even though room geometry is immutable until the room tiles, cell art, palette, baked AO, room scene, or voxel assets change. The window path also rendered a fixed 1280x960 target even when the real output was 640x576. Normal sprite summaries were emitted at info/warn level every frame.

## Resolution

`app::LiveGeometryCache` retains the immutable mesh under its exact live inputs; model reload explicitly clears it. Mesh/model GPU buffers upload only on a cache miss, sprites and camera remain dynamic, the offscreen target uses `Window::output_size`, and routine sprite summaries are render-channel debug lines.

The original cache still incorrectly treated animated BG atlas pixels as geometry. Issue #73 records the second root cause and the texture-only lifetime that removed the remaining 25-chunk rebuilds.

## Verification

Map $00 room (5,6), 44,346 authored voxel faces / 125,112 terrain vertices: the old path took 4.96 s for 60 no-vsync frames. The corrected path took 3.79 s for 180 frames and 10.80 s for 600 frames including startup, while logging/building the room once. Focused app/world/voxel/room-geometry/woven-model/format/structure tests pass.

## What would reopen this

An unchanged live scene invokes `build_room_mesh` or static GPU uploads more than once, a changed room/art/palette/AO input reuses stale geometry, atlas animation stops refreshing its resident texture, or sustained authored-room playback drops materially below the Game Boy frame rate on the same system.
