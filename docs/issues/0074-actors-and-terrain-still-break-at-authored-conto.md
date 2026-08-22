---
id: 74
title: Actors and terrain still break at authored contour boundaries
status: resolved
symptom: An enemy is mostly occluded inside the upper-right raised ground in room (7,5), and the streamed southern room (7,6) ends an angled cliff contour in a clear-colour slit.
tags: terrain,sprites,depth,contour,enhanced-world
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

Two independent ownership errors appeared in one connected-world frame. Actor WRAM Y is already the
16px metasprite baseline, but `build_actor_sprite_batch` added 16 again and spatially snapped every
actor overlapping a climb corridor onto it. Slot 8 was moved from the level-3 support at
`(7.5,3,3.0625)` to the vine at `(7.5,1.9375,6.5)`, where correct depth testing hid it.

The marked slit belongs to room `(7,6)`, not `(7,5)`. Generic patterns raised a six-cell rectangle,
flattened `$6e/$69` as shadows, and emitted only a south-facing wall. The actual collision loop has
area 5.5 and includes an east return plus the diagonal `(2,2)->(1,3)`, so the rectangle left that
side surface completely unowned. Three `(7,5)` interior diagonals were also incorrectly marked open
merely because one endpoint touched the north boundary.

## What was tried / dead ends

Changing sprite draw order, disabling depth, adding a depth bias, or adding one rectangular east
wall would hide symptoms while preserving the wrong actor position or terrain topology. The yaw-45
headless render proved the contour wedge was renderer clear colour, not z-fighting.

## Resolution

### Resolution (2026-08-22)
Corrected actor centre/baseline coordinates and gated climb projection with setFrameForObject metatile attribute $0800. Authored exact closed supports/facades for room (7,6), closed the three false-open diagonals in (7,5), and made the parser reject non-boundary open edges. Focused tests pass 61/61 and headless default/yaw-45 renders contain no clear-colour pixels in the repaired contour masks.
