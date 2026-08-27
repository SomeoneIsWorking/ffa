---
id: C100
kind: claim
status: holds
created: 2026-08-27
tags: terrain,ffa,geometry
depends: src/world/cliff_embedding.cpp#CliffEmbedding::build, tests/room_patterns_tests.cpp
---

## Claim

Map `$00`'s pictured cliff depth is not metric elevation, but its whole-map upper/lower graph has a valid ordinal embedding.

## Evidence

The supported ROM yields 15 horizontal components and 22 acyclic ordering relations at runtime; minimal ranks span 0..4 while 20/22 assigned differences disagree with pictured depth. `room_patterns_tests` rejects the direct-3 versus indirect-5 contradiction as metric, resolves it ordinally, and rejects both cycles and orphan plateaus.

## What would falsify it

A supported-ROM build produces a cycle or component without a descending path to the base, or an independent source proves pictured facade depth is the metric elevation difference.
