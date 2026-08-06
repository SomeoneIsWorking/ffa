---
id: 27
title: Fitting the entity collision offset to 5 samples is not evidence
status: open
symptom: An offset of (+16,+0) put 5 of 5 standing entities on walkable terrain, which looked like a result
tags: collision,statistics,method
created: 2026-08-06
updated: 2026-08-06
---

It is not. Type 5 covers 46% of cells in those rooms, so five random points all landing on it has probability 0.021 — and trying 25 candidate offsets gives a 41% chance that at least one scores 5/5 purely by luck. The fit is consistent with noise.

What IS established is the terrain-type field itself (metatile byte 5, low 3 bits; type 4 solid, type 5 walkable), from the code plus room shapes.

To actually determine the collision origin: harvest per-frame player positions across many rooms (thousands of samples, not five), or decompile the caller that computes the coordinate passed to getRoomMetaTileAttributes — checkObjectTileCollisions adds 1 to both coordinates before calling, which is a concrete lead worth following instead of fitting.
