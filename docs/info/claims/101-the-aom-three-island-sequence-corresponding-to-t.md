---
id: C101
kind: claim
status: holds
created: 2026-08-28
tags: terrain,aom,geometry
depends: tools/aom_vita_geometry.py#extract_visual_meshes, tools/compare_runtime_aom.py#connected_window
---

## Claim

The AoM three-island sequence corresponding to the FFA cliff region spans three successive southward room meshes, M0000_07_04 through M0000_07_06

## Evidence

Decoded SMDL bounds are x 70..80 cells for all three and z 32..40.158, 40..48, and 48..56 respectively; their 578+1175+546 triangles render as the northern island and the two structures south of it. A connected 3x3 window centered at (7,5) retains all nine named room cells and 5,954 triangles.

## What would falsify it

A Vita frame or decoded map-space trace shows these three named meshes do not stream successively southward, or a corrected SMDL parser changes their registered bounds
