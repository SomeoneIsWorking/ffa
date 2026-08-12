---
id: C043
kind: claim
status: holds
created: 2026-08-12
tags: timing,reimpl,cycles
depends: third_party/FFA-Disassembly/src/bank00.asm, src/probe/trace_points.cpp
---

## Claim

The rLY deadline in processBackgroundRenderRequests almost never truncates real work: 0-3 truncations per 3000 frames, so a native tick that never truncates diverges negligibly

## Evidence

processBackgroundRenderRequests (00:$1dda) has THREE gates before it does anything, read from bank00.asm: 'ret Z' if wBackgroundRenderRequestCount == 0 ($1ddf), 'ret NZ' if wVBlankDone != 1 ($1de5 — so a CATCH-UP tick skips this work entirely, by the game's own design), and only then the rLY deadline 'ret NC' if rLY >= $8c ($1de6-$1dea). $1de6 is reached only when there IS pending work on a leading tick; $1deb is reached only when the deadline was passed. Difference = truncations. Measured with instrument I007 over 3000 frames each: ffa.state (BASE rom) 3000 calls / 29 reached the gate / 29 passed / 0 TRUNCATED; dx.state 2985 / 61 / 60 / 1; dx-cave.state 2999 / 162 / 159 / 3. Only 1-5% of calls even reach the deadline — the queue is empty the rest of the time. DECISION RELEVANCE: this sizes the risk in a shipping 'never truncate' tick policy for frontier step reimpl-tick. At 0-3 events per 3000 frames the authored divergence is 'a few tiles land a frame earlier', which is nothing; had it been frequent during gameplay the policy would have needed defending. Confined to room transitions in the samples taken.

## What would falsify it

if a workload is found where truncations are frequent during ordinary gameplay rather than at room transitions, the never-truncate policy needs defending rather than asserting. The measurement varies with content (0, 1 and 3 across three fixtures, and 29 vs 162 gate arrivals) so it is not pinned at a constant and reports a positive in one class and zero in another. Also falsified if the INNER loop's rLY re-test at 00:$1e0e truncates often while the entry gate does not — that path is NOT measured here and is the known blind spot; $1e0e reaches $ff44 through 'ldh A,[C]' and needs its own trace.
