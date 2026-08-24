---
id: 75
title: Connected terrain contours are topologically correct but render as giant striped slabs
status: resolved
symptom: Map 00 room (7,5) has continuous cross-room cliffs now, but the live diorama is dominated by four/five-cell vertical walls and repeated rock wallpaper; the eastern contour reads as a bridge-like slab.
tags: terrain,rendering,visual,cliff,enhanced-world
created: 2026-08-24
updated: 2026-08-24
---

## Root cause

The contour migration fixed X/Z ownership but preserved imported terrain tier numbers as literal
world Y coordinates. In this renderer one horizontal guest cell is one world unit, so source tiers
4 and 5 became four- and five-cell towers. The facade mapper then stretched the correct three-row
pixel-art strips over those excessive heights, making connected contours read as striped slabs.
Every vertical field repeated the same semantic error: supports, level rows, facade endpoints, and
climb endpoints had no shared tier-to-world conversion boundary.

## What was tried / dead ends

Camera pitches 60/66/72 degrees hid progressively more wall area but retained the stacked-box
silhouette. A half-cell tier reduced the towers but still left 2-2.5-cell relief dominating a room
whose established short-cliff treatment is about one cell high. Neither changed the actual contour
topology, and camera framing alone could not repair the scale mismatch.

## Resolution

`terrain_tier_to_world` now converts all authored vertical values exactly once during parsing, at
one quarter guest-cell per source tier. The maximum tier-five support is therefore 1.25 world units,
while tiers 1/3/4/5 remain ordered and distinct. The conversion feeds caps, walk surfaces, facade
tops and bottoms, climbs, actor placement, and closure skirts from the same values; map-space X/Z
polygons and cross-room seam validation are unchanged. The focused gate passes 65/65, and the live
native-dx.state Vulkan frame retains continuous contours without the former tower silhouette.

### Resolution (2026-08-24)
Resolved the vertical semantic mismatch at the parser boundary: all authored terrain tiers now use one quarter-cell world height, preserving cross-room topology and tier ordering while reducing tier five from a five-cell tower to 1.25 cells. The 65-check geometry gate and live native-dx Vulkan render pass.
