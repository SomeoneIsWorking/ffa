---
id: C100
kind: claim
status: holds
created: 2026-08-27
tags: terrain,ffa,geometry
depends: src/world/cliff_embedding.cpp#CliffEmbedding::build, tests/room_patterns_tests.cpp
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:46:08
---

## Claim

Map `$00`'s pictured cliff depth is not metric elevation, but its whole-map upper/lower graph has a valid ordinal embedding.

## Evidence

The supported ROM yields 15 horizontal components and 22 acyclic ordering relations at runtime; minimal ranks span 0..4 while 20/22 assigned differences disagree with pictured depth. `room_patterns_tests` rejects the direct-3 versus indirect-5 contradiction as metric, resolves it ordinally, and rejects both cycles and orphan plateaus.

## What would falsify it

A supported-ROM build produces a cycle or component without a descending path to the base, or an independent source proves pictured facade depth is the metric elevation difference.

## Re-confirmed 2026-08-27

Commit d2594cc passed the complete format, structure, instrument, 26/26 CTest, 16/16 application, and clang-tidy gate; real Vulkan room (7,4) then reported 15 components, 22 relations, 20 pictured-depth conflicts, ordinal levels 0..4, 293 globally profiled cells, and 22 profiles in the active room.

## Re-confirmed 2026-08-28

Commit 9f0f17c passed the complete gate. The supported ROM still yields 15 components and 22 acyclic relations with ordinal proof levels 0..4; authored metric calibration is separate and preserves every relation rather than treating pictured depth as height.
