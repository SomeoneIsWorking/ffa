---
id: I023
kind: instrument
status: trusted
created: 2026-08-26
---

## Instrument

tools/derive_ffa_terrain.py

## Validated by

Synthetic nested terraces force three distinct nonzero answers (levels 6/4/5), while the real map overlay reaches 15/15 components and visibly isolates the previously authored three-island room.

## Known failure modes

Only map `$00` has been validated. The solver refuses an unreachable horizontal component, but a
reachable yet wrongly directed corner/facade classification would need the source-art overlay or an
independent authored room to expose it.
