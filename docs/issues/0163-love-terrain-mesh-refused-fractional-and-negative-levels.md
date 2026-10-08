---
id: 163
title: The LÖVE terrain mesh refused fractional levels and left sunken cells open
status: resolved
symptom: Any level-row value that is not a whole number crashed `TerrainGeometry.build` (nil colour), and a floor beside a negative-level cell drew a zero-height wall.
tags: love,render,terrain,S005
created: 2026-10-08
updated: 2026-10-08
state-items: S005
---

## Cause

`love/render/terrain_geometry.lua:color_for` indexed its seven-entry palette with the raw level, so
`2.5` or `-0.5` read past the table. `append_cells` clamped a side's bottom to `math.max(0, adjacent)`,
so a cell at 0 beside one at -0.5 got a wall from 0 to 0 and the gap stayed open. The parser and the
1/16 lattice allow both values; no checked-in room used them until the (3,6)/(3,7) pond at -0.5.

## Fix

The palette cycles per whole level (`math.floor`), and a side runs down to the neighbour's level.
`love/render/diorama_selftest.lua` builds a 0 / -0.5 pair: it crashed before and now finds a -0.5..0
wall.
