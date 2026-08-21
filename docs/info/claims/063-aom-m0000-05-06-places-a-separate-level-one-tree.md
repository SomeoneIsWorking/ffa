---
id: C063
kind: claim
status: holds
created: 2026-08-21
tags: hd2d,authoring,reference,tree
depends: src/world/room_prop_geometry.cpp#append_room_props
reconfirmed: 2026-08-21
verified_at: 2026-08-21 12:52:12
---

## Claim

AoM M0000_05_06 places a separate level-one tree on the west cliff cell at FFA coordinate (0,4), so the diorama needs an independently authored same-cell prop rather than another ground tile or a tree baked into the cliff

## Evidence

Parsing the supplied AoM `M0000_05_06.odt` with the project's roomdata parser yields object record
26: tree object id 1 at local centre `(0.5,4.5)`, level 1. The FFA room grid has metatile `$51` at
`(0,4)`, already occupied by `cliff_wall_west_lower`. The scene now adds a `conifer` prop at `(0,4)`,
level 1, with palette source `$37`; `world_tests` verifies the parsed entry and shipping geometry
anchor, bounds, height, and colours, and `layout-tree-prop-perspective.png` shows the result.

## What would falsify it

the AoM ODT object interpretation or room correspondence is disproved, or a shipping render omits/misplaces the tree while these tests still pass

## Re-confirmed 2026-08-21

Verified 2026-08-21: the parsed scene contains exactly one prop at cell (0,4), level 1; the shipping mesh test emits it within that cell using the requested live tree palette; the real DX perspective render shows it on the west terrace; full 14/14 CTest, binary selftest, clang-format, structure and clang-tidy passed.

## Re-confirmed 2026-08-21

Reverified after ed2874b landed: the room still loads one level-one conifer prop at cell (0,4), the focused geometry test and full 15/15 suite pass, and no camera-only change touched room prop emission.
