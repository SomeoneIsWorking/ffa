---
id: 35
title: A native override that is per-call identical still changes the game
status: resolved
symptom: MultiplyHL_by_A=on: verify mode reports 114/114 calls identical, yet with the override ON the world state diverges — 202 WRAM bytes at frame 1500, including object slots and boss HP
tags: hooks,overrides,timing,gotcha
created: 2026-08-11
updated: 2026-08-11
---

**Symptom:** the native `MultiplyHL_by_A` agrees with the ROM on every call — 114 of 114 compared
in verify mode, registers and flags — and yet running it with `=on` produces a different game.
WRAM at frame 1500 of `tests/fixtures/enemies.log`: 0 bytes differ at frame 400, 54 at frame 600,
202 by 1500, and by then the differences are in `wObjectRuntimeData`, `wCurrentBossHP`,
`wDamageDoneToBoss` and the boss pattern state. Real divergence, not phase.

**Cause: CYCLES, not results.** The override replaces a routine of a few hundred cycles with a
native body plus a synthesised `ret` — 16 cycles. FFA spends the cycles it saves, because part of
its frame is gated on the PPU's line counter, not on a fixed work list. `processBackgroundRender
Requests` (bank00 $1dda) returns early if `rLY >= $8c`, and its inner copy loop
(`.loop_inner`, $1e0e) re-reads `rLY` every iteration and stops at the same threshold. So the
number of tile copies a frame completes depends on how many cycles were left when it got there.
Change that and the queue drains differently; the first divergences are exactly `wVBlankDone` and
`wTileCopyRequestData`, and gameplay follows from there.

Ruled out: the RNG. `getRandomByte` ($2b1e) is a pure walk over `wRndState0/1` and a ROM table —
it reads no timer and no LY, so it is not the coupling.

**What this means for the design.** `verify` proves a body computes the same answer. It does NOT
prove the override is transparent, and nothing that replaces a routine with fewer cycles can be
transparent in this game. So:

- A routine stays at `verify` until there is a reason to change behaviour. `on` is for overrides
  that are MEANT to change something (smooth movement, a continuous camera), not a faithfulness
  mode.
- A cycle-faithful `on` would need the override to consume the cycles the original did. That is not
  built and is not pretended to be: the mode's log says how many calls it served, and this entry
  says what that costs.
- The A/B evidence must be whole-state, never registers alone. Registers alone said this was
  perfect.
