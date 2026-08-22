---
id: C069
kind: claim
status: holds
created: 2026-08-22
tags: render,patterns,performance
depends: src/world/room_patterns.cpp#synthesize_room_scene
reconfirmed: 2026-08-22
verified_at: 2026-08-22 13:05:32
---

## Claim

Reusable pattern cliffs are grouped upright wall planes; they do not instantiate multi-cell landmark voxel assets per detected cell.

## Evidence

Issue #64: the real radius-two map `$00:(5,6)` stream emits zero warnings and 233,374 model faces after the wall-plane change, versus 185 warnings and 1,264,253 model faces when landmark cliffs were stamped per cell. room_patterns_tests derives the one-cliff terrain mesh as 80 ground cells plus one wall plane and preserves both Tree / Cliff / Land tree placements.

## What would falsify it

A pattern cliff names a voxel model, a real connected stream reports out-of-footprint cliff voxels, or Tree / Cliff / Land no longer yields a raised tree-art cap plus level-one tree prop.

## Re-confirmed 2026-08-22

Room-pattern tests still verify grouped upright cliff planes and tree-on-cliff retention after nearest-ground recovery; a 25-chunk headless replay emitted zero pattern warnings, and the full verifier passed.

## Re-confirmed 2026-08-22

The landed pattern test verifies grouped upright cliff planes and tree-on-cliff composition, the 25-chunk headless replay emits no pattern warning, and all 20 tests pass.
