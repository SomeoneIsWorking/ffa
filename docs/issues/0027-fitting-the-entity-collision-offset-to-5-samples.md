---
id: 27
title: Fitting the entity collision offset to 5 samples is not evidence
status: resolved
symptom: An offset of (+16,+0) put 5 of 5 standing entities on walkable terrain, which looked like a result
tags: collision,statistics,method
created: 2026-08-06
updated: 2026-08-06
---

It is not. Type 5 covers 46% of cells in those rooms, so five random points all landing on it has probability 0.021 — and trying 25 candidate offsets gives a 41% chance that at least one scores 5/5 purely by luck. The fit is consistent with noise.

What IS established is the terrain-type field itself (metatile byte 5, low 3 bits; type 4 solid, type 5 walkable), from the code plus room shapes.

To actually determine the collision origin: harvest per-frame player positions across many rooms (thousands of samples, not five), or decompile the caller that computes the coordinate passed to getRoomMetaTileAttributes — checkObjectTileCollisions adds 1 to both coordinates before calling, which is a concrete lead worth following instead of fitting.

## Resolution (2026-10-04) — the fit was never in the code; the missing check was on the origin

**The fitted number was not in the code to delete.** What was missing was any check on the *origin*.

`src/probe/collision_check.cpp` evaluates `world::tile_collision` on the guest's own `D`/`E` at
`checkTileCollision`, and the rule is a function of `D` and `E` that never sees a pixel — so a fitted
origin and the transcribed one both scored 279/279. Worse, the origin was written out **twice**
(`collision_check.cpp` and `explorer.cpp`), which is exactly how a fitted constant survives a refactor.

**Recovered rule:** `getObjectPositionAndCollisionInfo` at bank00 **`$0678`** — `srl D ×3 / dec D / dec D`
(`$0685-$068c`) and `srl E ×3 / dec E` (`$068d-$0693`), giving `D = (y >> 3) - 2` and `E = (x >> 3) - 1` in
**byte** arithmetic. The wrap is load-bearing for `$16af`'s clamp.

Now one owner: `world::tile_origin(x, y)` in `src/world/collision.{h,cpp}`, called from both former copies.

**The discriminating test** is an in-guest oracle in the collision probe that captures `HL`, `y = [HL+4]`
and `x = [HL+5]` at `$0678` entry and compares `D`/`E` at the `$0694` return against the formula — **per
call, on the guest's own bytes, with no delta and no frame selection**. `scripts/check-collision.sh` now
fails on any disagreement **and** on zero origin calls, so the check cannot pass by never running.
**Measured: 1931 calls, 1931 agreed, 0 disagreed** on `enemies.log`.

**Mutation — the issue's fitted `(+16,+0)`, injected as `E = (x>>3)+1`:**

```
ORIGIN DISAGREE: object at $c240 pixel (80,96) — the game computed D=10 E=9,
src/world/collision.cpp says D=10 E=11
gate exit 1
```

`tests/world_tests.cpp::test_tile_origin` also goes red (`E is not shifted by the fitted +16 pixels`).
