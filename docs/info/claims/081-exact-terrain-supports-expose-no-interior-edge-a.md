---
id: C081
kind: claim
status: falsified
created: 2026-08-22
tags: terrain,rendering
depends: src/world/terrain_layout.cpp#validate_support, src/world/terrain_support_geometry.cpp#append_terrain_support_skirts, data/diorama/terrain/00-07-06.terrain, tests/room_patterns_tests.cpp
falsified_on: 2026-08-24
---

## Claim

Exact terrain supports expose no interior edge as an open room seam in authored map $00 rooms (7,5) and (7,6).

## Evidence

The parser rejects an open edge unless both endpoints share one room boundary. Tests require room (7,5) eight closure skirts and room (7,6) exact support areas 5.5+2.0 with four facade segments and one remaining skirt. Default and yaw-45 headless contour crops contain zero clear-colour #1A1C29 pixels.

## What would falsify it

Any authored non-boundary edge is accepted as open, cap area differs from 29 or 7.5 cell^2, or a headless contour mask contains renderer clear colour.

## FALSIFIED 2026-08-24

The user observed the connected frame still had broken contours. Its parser gate only proved that a manually open edge lay on some room boundary; it never proved the same support continued through the neighboring room, and the authored supports had been split by room.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
