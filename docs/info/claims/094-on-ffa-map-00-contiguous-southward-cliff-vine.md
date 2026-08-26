---
id: C094
kind: claim
status: falsified
created: 2026-08-26
tags: terrain,contour,ffa
depends: tools/ffa_contours.py#derive_contours, tools/generate_ffa_world_terrain.py#generate
falsified_on: 2026-08-27
---

## Claim

On FFA map $00, the shortest contiguous southward cliff/vine facade descent encodes a relative
terrace level for every horizontal component.

## Evidence

tools/derive_ffa_terrain.py measured 5,358 facade cells, 15 components, 22 directed candidates, 15
selected shortest-path edges, and 15/15 reached; room (7,4) derived area/level pairs 10/6, 6/4, and
4/5; tools/generate_ffa_world_terrain.py packed the non-overridden field losslessly and the runtime
loaded it.

## What would falsify it

Any decoded map-$00 horizontal component lacks a descending path, the shortest-path field changes
when an unrelated facade is added, the overlay marks facade art as a cap, or an independently
evidenced room topology disagrees with its derived relative level.

## FALSIFIED 2026-08-27

The 15-component shortest-path result measures depth in FFA's projected source picture, but the user's runtime screenshot falsified treating that depth as geographic terrace elevation. The contour graph remains a diagnostic measurement; it is not product world-height authority.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
