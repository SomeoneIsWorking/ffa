---
id: 39
title: A slot scan that reads uninitialised WRAM gives a different answer every run
status: resolved
symptom: collision-byte tally over s.entities differs across three runs of the same deterministic replay
tags: instrument
created: 2026-08-12
updated: 2026-08-12
---

A live-object collision-byte tally was added to the collision probe and REMOVED the same session,
uncommitted, because it was non-deterministic.

WHAT IT DID: walked s.entities every frame and collected the collision byte of every object where
active() was true (raw_facing != $ff), to answer "do objects with the flying or water bits set even
exist where the probe can reach". It reported that all eight movement modes were present in the
world.

WHY IT IS WRONG: three runs of the SAME deterministic replay gave three different byte sets
($00 $08 $10 $20 $40 $7a ... / $00 $12 $20 $40 $4a ... / $00 $20 $35 $3b ...). The call tallies from
the same runs were identical every time (494 calls, mode 0: 152, mode 1: 342). So the stable half is
the guest's own calls and the unstable half is the slot scan: active() admits slots the game has
never initialised, and their contents differ per run — most likely because SameBoy does not boot
with a fixed WRAM pattern.

It would have supported a confident and false conclusion: "objects of every mode exist and simply
take another code path", when the truth is that the scan was reading uninitialised memory.

IF SOMEONE WANTS THIS MEASUREMENT: active() is not a validity test. Find what the game itself uses
to decide a slot is live — the object count or whatever loop bound the update dispatcher uses — and
filter on that. Then re-run the SAME replay three times and require an identical answer before
believing a single number from it.

The stable claim about modes stands on the call tallies alone and is recorded as C032.

## Resolution (2026-10-04) — reproduced live; two independent causes

**Reproduced first:** 8 runs of the same replay gave **two different answers** (5 vs 6 on screen; 18/19/19
in use), with every byte of every slot differing. Two causes, neither of which was the slot scan's logic:

1. **`Entity::active()` (`raw_facing != $ff`) is the guest's own test** — it appears at `createObject
   $0a81`, `destroyObject $0af5` and `processPhysicsForObject $06aa` — but it is meaningless until
   **`initObjects` (bank00 `$0bd1`, called from `initMisc $20af`) writes `$ff` to byte 0 of all twenty
   slots.** Reading before that point sees 19 phantom entities.
2. **The replay was never deterministic.** `third_party/SameBoy/Core/random.c:29` seeds power-on RAM from
   `time(NULL)` in a **library constructor**, and `reset_ram` (`Core/gb.c:1469`) fills DMG-B WRAM from it.
   A "deterministic replay" was not deterministic, independent of anything in this repository.

**Both fixed:**

- `Machine` pins the seed (`GB_random_seed`, set before `GB_init`), so power-on RAM stops varying with wall
  clock.
- `Entity::guest_written` additionally requires slot *i*'s shadow-OAM pointer (`+08`) to be the one
  `initObjects` assigns: `wOAMBuffer + 8*i`. The stride is **8, not 16** — `pop DE` at `$0bf3` advances by
  eight, matching `destroyObject`'s 8-byte fill.

**Measured: 10/10 runs now identical.** Pre-`initObjects` reports **0** entities instead of 19 phantoms, and
post-`initObjects` counts are unchanged (12 in use / 6 on screen on `enemies.log`); `check-state.sh` is
green.

**Test:** `test_slot_scan_ignores_power_on_ram` in `tests/game_tests.cpp`. **Mutations:** (a) drop
`guest_written` → 2 failures and the count returns to garbage; (b) drop the seed pin → **6 runs land on two
different maps** (`$08` and `$25`) and two different rooms.
