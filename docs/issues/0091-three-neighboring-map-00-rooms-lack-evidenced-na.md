---
id: 91
title: Three neighboring map-00 rooms lack evidenced native terrain ownership
status: resolved
symptom: Map $00 rooms (6,4), (8,4), and (6,5) show AoM stacked geometry but no FFA/native elevated contour ownership
tags: terrain,voxel,authoring,aom,coverage,blocker
created: 2026-08-28
updated: 2026-08-28
---

# Finding

The next authoring batch was deliberately left absent. The base FFA room data identifies 44/56/64 ground cells after 36/24/16 wall cells in rooms (6,4), (8,4), and (6,5), but no verified native elevated contour ownership. The offline AoM reference has floors spanning y=10–11, y=5–10, and approximately y=-0.75–11 respectively, with surfaces crossing room boundaries and partial occlusion. The current room terrain contract also requires facade ownership.

## Cause

The available FFA evidence is a 2D metatile/collision view, while the AoM cache is a visual reference whose stacked surfaces do not establish room-local ownership or climb/wall semantics. A new room-local level/facade file would therefore fabricate topology.

## Required evidence

A reviewed semantic ownership manifest for each room: 1/16-lattice occupancy or support topology, base elevations, facade ownership, and cross-room wall/climb ownership.

## Affected state

The three room files were subsequently added after the user explicitly authorized AoM-guided new
topology. The native authoring audit then reported 10/1068 playable room views; AoM cache/triangles
remain excluded from runtime.

### Resolution (2026-08-28)
User clarified that AoM is explicitly authorized to guide new topology. Added hand-authored 1/16-lattice terrain views in data/diorama/terrain/00-06-04.terrain, 00-08-04.terrain, and 00-06-05.terrain with room-local levels, facade ownership, and one climb; room_patterns now loads 9 native terrain views and passes 103 checks. The AoM cache/triangles remain offline-only.

### Follow-up (2026-08-28)
Added the next hand-authored westward batch in `data/diorama/terrain/00-05-04.terrain`,
`00-05-05.terrain`, and `00-05-06.terrain`. The Godot topology now loads twelve authored map-$00
terrain views and its audit reports 13/1068 playable room views; no AoM geometry or ROM game code
is used by the native runtime.
