---
id: 39
title: A slot scan that reads uninitialised WRAM gives a different answer every run
status: open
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
