---
id: C063
kind: claim
status: falsified
created: 2026-08-21
tags: hd2d,authoring,reference,tree
depends: src/world/room_patterns.cpp#synthesize_room_scene, src/world/room_prop_geometry.cpp#append_room_props
reconfirmed: 2026-08-22
verified_at: 2026-08-22 13:05:31
falsified_on: 2026-08-27
---

## Claim

AoM M0000_05_06 places a separate level-one tree on the west cliff cell at FFA coordinate (0,4), so the diorama needs an independently authored same-cell prop rather than another ground tile or a tree baked into the cliff

## Evidence

Parsing the supplied AoM `M0000_05_06.odt` with the project's roomdata parser yields object record
26: tree object id 1 at local centre `(0.5,4.5)`, level 1. The FFA room grid has tree `$37` at
`(0,3)` immediately above cliff `$51` at `(0,4)`. The reusable Tree / Cliff / Land pattern now
retains `$37` on the collapsed cliff cap and adds a `conifer` prop at `(0,4)`, level 1, using the
tree palette. Focused tests require the cliff to emit its upright wall plane and both tree models to
emit real faces occupying the original and composite cells.

## What would falsify it

the AoM ODT object interpretation or room correspondence is disproved, or a shipping render omits/misplaces the tree while these tests still pass

## Re-confirmed 2026-08-21

Verified 2026-08-21: the parsed scene contains exactly one prop at cell (0,4), level 1; the shipping mesh test emits it within that cell using the requested live tree palette; the real DX perspective render shows it on the west terrace; full 14/14 CTest, binary selftest, clang-format, structure and clang-tidy passed.

## Re-confirmed 2026-08-21

Reverified after ed2874b landed: the room still loads one level-one conifer prop at cell (0,4), the focused geometry test and full 15/15 suite pass, and no camera-only change touched room prop emission.

## Re-confirmed 2026-08-22

The focused pattern test requires Tree / Cliff / Land to emit the original tree, textured cliff, and same-cell level-one tree prop, with model vertices in both cells. A real map 00 room 5,6 DX render shows the composite.

## Re-confirmed 2026-08-22

The post-fix pattern test requires the raised tree-art cap, fixed-front wall plane, and separate level-one conifer prop; its exact terrain count rejects the former dense cliff model. The real DX render shows the tree-covered west cliff and the full verifier passed.

## Re-confirmed 2026-08-22

The final pattern test requires Tree / Cliff / Land to retain the tree-art cap and separate level-one conifer prop while the cliff remains a wall plane; all 20 tests pass.

## FALSIFIED 2026-08-27

The AoM object observation may remain a reference fact, but the product conclusion is rejected: the corrected FFA presentation has no geographic level-one cliff cap. The same-cell tree prop stays on the shared source plane, and Vita cannot supply its height.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
