---
id: 77
title: Generated closure walls stretch one cliff tile across long voxel edges
status: resolved
symptom: Long generated cliff walls render as broad horizontal bands like a smooth contour; short return corners smear the same source artwork.
tags: terrain,rendering,visual,cliff,voxel,texture,uv,generated-world
created: 2026-08-25
updated: 2026-08-25
---

## Symptom
Long generated closure walls render as broad horizontal bands and look like smooth contours even though the wall geometry remains on the 1/4-cell voxel grid. Short return corners smear the same way.

## Root cause
`append_terrain_support_skirts` supplies a one-column art block to `append_terrain_voxel_wall` for every closure edge. The wall mapper fits the supplied block across the entire edge, so a single 16-pixel metatile is stretched over any multi-cell span.

## Evidence
User close-ups on 2026-08-25 show intact large wall boxes with horizontally enlarged cliff pixels. Code inspection finds `source_cols=1` for every generic skirt while explicit facades pass their authored column count.

### Resolution (2026-08-25)
`terrain_voxel_wall` now owns a separate repeating-art path for generic closure walls: four source
pixels per 1/4-cell voxel in X/Z and Y, with repeated metatiles covering the span and a clipped
fractional tail. Authored multi-column facades remain fitted because their source column count is
explicit room data. No support outline, elevation, wall extent, or voxel size changed. The focused
test constructs 1.25-cell front and return edges at 1.25-cell height, proves their two-by-two source
grids, and compares the first cell's UVs with the fractional tails one cell later. The room-pattern
gate passes 70/70, the complete verifier passes 25/25, and an offscreen Vulkan render of map `$00`
room `(5,6)` shows the same large boxes with local cliff artwork repeating at native scale.
