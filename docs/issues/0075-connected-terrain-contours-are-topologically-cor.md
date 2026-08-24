---
id: 75
title: Connected terrain contours rendered as smooth stretched planes instead of voxels
status: resolved
symptom: Map 00 room (7,5) has continuous cross-room cliffs, but their smooth polygon caps and planar textured walls make the contour silhouettes ugly and inconsistent with the voxel diorama.
tags: terrain,rendering,visual,cliff,enhanced-world
created: 2026-08-24
updated: 2026-08-24
---

## Root cause

The cross-room migration fixed topology but retained the old surface emitters. Support caps were
arbitrary clipped triangles, and facades/closures were large standing quads with the source picture
interpolated across them. The contour geometry therefore stayed smooth and planar while every
hand-authored model around it used voxel geometry. Diagonal paths especially read as cut polygon
slabs rather than part of the same voxel world.

## What was tried / dead ends

Camera pitches 60/66/72 degrees only hid portions of the planar walls. The first attempted fix
misread "ugly contours" as excessive Y scale and reduced the authored levels to quarter height.
That changed the cliffs instead of their contours and was rejected by the user; the conversion and
all dependent actor/climb/facade changes were removed. The first coarse-voxel version then sampled
only one source pixel per large face, visibly destroying the cliff texture. Geometry and texture
resolution are now independent. Levels 1/3/4/5 remain unchanged.

## Resolution

Support caps now emit one textured top face per selected 1/4-cell terrain voxel. Exact polygon coverage
ranks boundary voxels so the discretized caps retain their authored 29/9.5/14.5 cell² areas rather
than growing around diagonals. `terrain_voxel_wall` converts every facade and closure segment into
an axis-aligned voxel staircase; each face maps its matching source-art subrectangle and splits only
where the live atlas or palette changes. Map polygons, seam pairing, walk surfaces, climb links, actors, and all Y
levels are unchanged. The focused gate passes 65/65, including a diagonal fixture with 32 exposed
voxel faces, and an offscreen native-dx Vulkan render shows the connected coarse-voxel contours.

### Resolution (2026-08-24)
Replaced smooth clipped caps and standing quads with coarse 1/4-cell terrain voxel tops and axis-aligned facade/closure staircases whose full source textures remain intact; original 1/3/4/5 elevations and shared map-space seam topology remain unchanged. The 65-check contour gate passes and an offscreen Vulkan capture verifies the result.
