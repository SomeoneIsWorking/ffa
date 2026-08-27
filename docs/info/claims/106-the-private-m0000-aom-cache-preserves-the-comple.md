---
id: C106
kind: claim
status: holds
created: 2026-08-28
tags: aom,geometry,native-game,cache
depends: tools/import_aom_world.py, tools/compare_aom_world_cache.py, src/world/aom_world_geometry.cpp
---

## Claim

The private M0000 AoM cache preserves the complete active-room-owned visual and collision geometry at runtime float precision.

## Evidence

import_aom_world reported a 16x17, 272/272 room denominator from the user-supplied 9,886-entry archive; compare_aom_world_cache found 0 geometry values beyond 1e-5 across 146,346 visual and 75,143 collision triangles, with maximum residual 7.48599e-06; the C++ loader independently loaded the real cache with the same counts.

## What would falsify it

Any source room is absent, an imported room span is incomplete, a visual/collision value differs by more than 1e-5, or the native loader reports a different denominator.
