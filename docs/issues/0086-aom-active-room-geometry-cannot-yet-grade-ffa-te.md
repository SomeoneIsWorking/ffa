---
id: 86
title: AoM comparison omitted the two island rooms south of M0000_07_04
status: resolved
symptom: The three-panel comparison showed only AoM's northern island and falsely concluded that AoM lacked FFA's three-island arrangement
tags: terrain,aom,ffa,validation,geometry
created: 2026-08-27
updated: 2026-08-27
---

The comparator selected exactly `M0000_07_04`. All 578 triangles survived clipping, but that file
only spans world Z 32..40.158. The matching sequence continues south in `M0000_07_05` (Z 40..48)
and `M0000_07_06` (Z 48..56). The missing denominator, not occlusion or clipping, caused the false
layout conclusion.

### Note (2026-08-27)
User observation falsified the premise: AoM has the matching southern islands in M0000_07_05 and M0000_07_06. The single-room comparator showed only M0000_07_04. Reworking the tool to compare a bounded connected room neighborhood.

### Resolution (2026-08-28)

`compare_runtime_aom.py` now decodes the complete AoM map, clips each room state to its named map
cell, and selects an explicit bounded neighborhood. Its selftest requires exactly 9/9 cells in a
3x3 window, including both rooms south of center, and rejects an out-of-map window. The real
center-`(7,5)`, radius-one run retained 9 cells and 5,954 triangles and visibly includes the full
north-to-south island sequence. I026 is distrusted; I027 and C101 record the corrected denominator.
