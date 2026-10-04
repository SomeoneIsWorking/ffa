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

### Note (2026-08-11)
BOUNDED BY CLAIM C026 (2026-08-11). This issue says 'nothing that replaces a routine with fewer cycles can be transparent in this game'. That is too strong as stated, and the correction matters because an impossibility stops work while a bounded problem does not.

The leak set is finite and now enumerated. rLY is read at six sites, rSTAT is polled at six more, there is NO read or write of any timer register in any bank, isrTimer is a dummy handler, and DisableLCD is called once at boot. And the two kinds behave oppositely: the rLY sites are one-shot DEADLINES that truncate work when the beam has passed a line, so finishing early changes how much gets done — those are the leaks; the six rSTAT sites are busy-waits that consume whatever is needed and therefore ABSORB timing differences instead of transmitting them.

METHOD WARNING carried from C026: a grep for the symbol 'rLY' finds five sites and misses 00:1e0e, which reaches $ff44 through 'ldh A,[C]'. The six rSTAT loops are invisible to that method too. Enumerate the indirect forms and trace each C.

The named cause here is also under-determined. The two symbols this issue cites as the first divergences belong to the MainLoop vblank catch-up loop (00:1fe7 dec [wVBlankDone] / jr NZ) and to vblankGraphicsVRAMCopy — not to processBackgroundRenderRequests, whose state is wBackgroundRenderRequests $c8e8 and which is gated on wVBlankDone==1 exactly, so during catch-up it does nothing at all. The catch-up loop is the coarser and more important coupling: cycles decide the NUMBER OF LOGIC TICKS per frame, not just a tile-copy count, and that was never recorded.

The decision-relevant number was also missing. MultiplyHL_by_A's ROM body costs roughly 376 cycles against 16 for the stub, about 360 saved per call; at 114 calls over ~1500 frames that averages ~27 cycles per frame, 0.04%% of a 70,224-cycle frame — and it still produced 202 divergent WRAM bytes. So the honest statement is not 'transparency is impossible' but 'one unlucky frame is enough, and for any routine reached during gameplay non-transparency is near-certain unless cycles are accounted for exactly'.

STILL TRUE and unchanged: nothing in the port is cycle-faithful, and 'on' remains honest only for overrides meant to change behaviour.

## Resolution (2026-10-04) — the per-call documentation was true; the *promotion rule* built on it was false

Measured both ways rather than argued:

- `verify` compares **354/354 calls identical** — every register, flags included. So the body really is
  redundant, per call.
- With the override `on`, **461 bytes of the whole machine state differ at frame 1500** (two `--save-state`
  dumps diffed). So it *does* change the game.

The difference is only the **cycle count** (16 vs ~376), and the frame is gated on `rLY` / the logic-tick
count. So the body is redundant and the timing is not.

The defect was the *rule*: **"a routine is only promoted to `on` after a session in `verify` with zero
mismatches."** That sentence was deleted — it is exactly backwards, since zero mismatches is the condition
for a routine being redundant. `Routine` now carries `changes_behaviour`; `MultiplyHL_by_A` declares
`false`, and `set_mode(..., kOn)` / `set_all(kOn)` **refuse**, naming the routine, `CYCLE`, `#35` and the
alternative. `Overrides::mode_of()` makes a refusal observable instead of silent.

`check-overrides.sh` is untouched and still passes 354/354.

**Test:** `test_on_is_refused_for_a_faithful_body` in `tests/hooks_tests.cpp`. **Mutation:** remove the
refusal → **10 failures**, including *"the refused `on` left the routine in verify rather than switching it
anyway."*
