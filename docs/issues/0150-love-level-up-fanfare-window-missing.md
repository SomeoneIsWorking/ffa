---
id: 150
title: LÖVE level-up lacks the FFA $21 fanfare window and re-emits stale $12 rows
status: resolved
symptom: The bounded level-up lifecycle differential cannot run because 21 of 159 guest events belong to a dialog $21 that LÖVE never opens, and the preview handoff synthesizes six $12 frame rows the guest does not draw.
tags: love,level-up,window,presentation,oracle
created: 2026-09-30
updated: 2026-10-04
state-items: S006,S010,S017
---

## Root cause

The retained guest producer `src/app/level_up_lifecycle_oracle_main.cpp` traces one bounded
five-input Power route as 159 ordered events, of which 21 are dialog `$21`: one `frame_setup`
(tick 2), eight `frame_row` (ticks 3-10), three `content_item` (ticks 10-12), nine `close_step`
(ticks 162-170) across a 150-tick hold. `love/game/level_up_window.lua` declares only the
`$12/$13/$14/$1a/$15` status dialogs and the `$17/$18/$19` chain; there is no `$21` window, no
fanfare hold and no fanfare close anywhere under `love/`.

Separately, at the preview-to-`$1a` handoff `_tick_content` sets `phase = OPENING` while the active
dialog is still `$12` and the transition is the completed `$18` one, so `Window:view()` appends a
synthesized `$12` layer carrying a stale `6/6` row state the guest never draws.

Measured: composing the shipping LÖVE owners over the same route emits 138 events against the
guest's 159; removing the `$21` events makes the first 72 events match exactly, and the final state
is already correct (level 2, stats `[3,4,2,3]`, HP 19/19, MP 6/6). The level-up *rules* are ported;
the presentation lifecycle is not.

## Required resolution

Port the `$21` window as a real owner (one setup tick, eight row draws, three content items, the
150-tick hold, nine-step close), stop synthesizing the stale `$12` layer in `Window:view()`, then
restore `tools/check_level_up_lifecycle_oracle.py` retargeted at a `love/oracle/level_up_lifecycle.lua`
runner. Acceptance: the dialog $21 block exact within the full ordered stream, and the remaining timing gaps named.
The music leg (guest temporary request `$1c` and restore of `$07`) stays blocked on issue 152.

## Correction to this issue's own measurement (2026-10-04)

Re-measured directly from the retained producer's trace, this issue's **event total was wrong by one**:

- **The event total is 159, not 160.** The trace holds 343 tick records and **159 ordered events**
  (15 `frame_setup`, 96 `frame_row`, 37 `content_item`, 9 `close_step`, 1 `level_increment`,
  1 `growth_commit`). The 160th was the completion record, which is not an event.

The LÖVE leg's own event count is **138**, so the missing `$21` block is exactly the 21-event
difference and the remaining 138 events are what must already match.

**Withdrawn — an earlier version of this section claimed the `$96`-tick hold was wrong.** It is not.
`$96` is a **hex** literal, and `0x96 = 150`, which is exactly the gap the trace shows between dialog
`$21`'s last `content_item` (tick 12) and its first `close_step` (tick 162). The source settles it:
`jp_02_49f7` at `02:49f7` does `ld A, $96` / `ld [wLevelUpFanfareDelay], A`, and `call_02_4a14` at
`02:4a71`/`$4a74` decrements it once per menu tick. So the delay and the measured gap are the same
number, and this issue's original wording was correct.

`tools/check_level_up_lifecycle_oracle.py` re-derives the fanfare figures from the guest trace in
`validate_guest` before comparing anything, and refuses a guest trace whose fanfare window disagrees —
so the denominator cannot be quietly narrowed to whatever the leg happens to produce. Its `--selftest`
rejects 22 mutations, including a dropped row, a row one tick late, a relabelled kind or dialog, an
eight-step close, a 149-tick hold, a wrong final level, wrong stats, a lost press on a tick that drew
nothing, and a lost input byte on a tick that did.

**One further fact the issue did not record:** the fanfare window is **purely time-driven**. The guest's
first A press is at tick 225, fifty-five ticks after the window closed, so the leg must open and close
`$21` on time alone. A leg that needed input to do it would be modelling something the guest never did,
and `validate_guest` refuses a guest trace that contradicts this.

## The `$21` window is ported (2026-10-04)

`love/game/level_up_window.lua` gained a `HOLDING` phase and the dialog itself. Every boundary is
grounded in the byte-identical disassembly, not in the trace:

| boundary | source |
| --- | --- |
| `$21` opens first, once per level-up | `startLevelUp` bank00 `$3e6b` writes `hCurrentMusic = $1c` then `wDialogType = $21` — the only `ld A, $21` / `ld [wDialogType], A` pair in the guest |
| 8 outer rows, 3 content items | `windowData.$21` bank02 `$5cf4` = `$00,$0a,$13,$07,$03,$10,$04`; height `$07` → `inc B` at `$6743` = 8 rows, byte 4 = 3 text rows |
| `$96`-tick hold | `jp_02_49f7` at `$49f7/$49f9` loads `wLevelUpFanfareDelay = $96`, and `call_02_4a14` at `$4a71/$4a74` decrements it once per menu tick |
| 9-step close | `dec [HL] / ret NZ` at `$4a74/$4a75` — the zero tick does not return, it falls into `openLevelUpStatusScreen` (`$4ee1`), whose `windowCloseAndRestoreHidden` is one `windowCloseInit` (`inc B` at `$66a0`) plus one per row: 9 executions for 8 rows |
| close → `$12` | `openLevelUpStatusScreen` sets `wDialogType = $12` after the close |

`preserve_layers` skips `$21`, so a post-growth preview refresh cannot replay the fanfare. The fanfare
reaches audio through an **injected** boundary — `LevelUp.new(progression, tables, music_request)`,
supplied by `love/app/session_bootstrap.lua` as `app.audio_session:music_request(id)` — rather than by
a second request path. `NewGameState.from_rom` takes it as an optional third argument, so the
differentially-verified 84/84 startup oracle and its leg are untouched by the wiring.

### The stale `$12` layer

`_tick_content`'s preview handoff set `phase = OPENING` while `active_dialog` was still `$12`, so
`view()`'s OPENING branch appended a synthesized `$12` layer carrying the completed `$18` transition's
6/6 rows and a 4-item count — a state the guest never draws. Fixed at the handoff, where `active_dialog`
becomes `$1a` on that tick, so nothing is synthesized.

### Evidence

- `love/game/level_up_fanfare_selftest.lua` exits 0. **Its own constants were mutation-tested
  independently of the agent's claim:** `FANFARE_HOLD_TICKS` `$96`→`$97`, `FANFARE_OUTER_ROWS` 8→`$60`
  and `FANFARE_CONTENT_ITEMS` 3→2 are each rejected (lines 100-102), and restoring the file passes.
- The pre-existing `love/game/level_up_window_selftest.lua` was **extended, not weakened**: the chain
  walk now opens `$21` first and the original assertion gained `window:view().active_dialog == 0x21`.
  No existing assertion was removed or relaxed.
- `love/game/level_up_window.lua` is 333 lines, under the 700 cap; `tools/check_structure.py` exits 0.

## The differential now runs: 71/159, and the `$21` block is inside the matching prefix (2026-10-04)

`love/oracle/level_up_lifecycle.lua` exists and `tools/check_level_up_lifecycle_oracle.py` runs it against
the retained producer. **The result is 71 of 159 ordered events exact, not 159.** Both streams carry 159
events, so nothing is being skipped or filtered — the tail is genuinely mis-timed.

**The fanfare window itself is fully matched.** The first 71 events agree, and they cover the entire `$21`
block (its 21 events) plus `$12`, `$13`, `$14` and `$1a`:

| block | events | matched |
| --- | --- | --- |
| `$21` fanfare | 21 | **all 21** |
| `$12` status | 17 | all 17 |
| `$13` | 5 | all 5 |
| `$14` | 14 rows + setup + items | all 20 |
| `$1a` setup | 1 | yes |
| `$15` | setup + 6 rows | 7 of 8 — **first divergence** |

The first divergence is event 71: `guest=(222, 0, 'content_item', 21)` against
`native=(223, 0, 'content_item', 21)` — dialog `$15`'s single content item, one tick late.

Fixing the `$21` handoff moved the matching prefix from **9 to 71**, and tick 225 (the first A press) now
matches the guest exactly. So the work this issue asked for is done and measured.

### What the remaining 88 events need, named rather than worked around

The guest runs several **menu-dispatcher latencies** the `LevelUp` owner does not model at all:

| gap | guest | LÖVE today |
| --- | --- | --- |
| press → level increment | 3 ticks (fn `$03`→`$05`→`$08`) | **0** |
| press → growth commit | 8 ticks | **0** |
| preview window start | press + 2 | press + 1 |
| `$15` content item | shares tick 222 with its handoff | tick 223 |
| `$19` rows | 3 rows, plus a 3-row `$18` redraw | tree says 6, no redraw |
| last press → sequence end | 3 ticks | 0 |

And one structural gap: the guest alternates `$18`/`$19` **one row each per tick** because two layers are
open simultaneously. The native window never opens two transitioning layers at once, so that alternation
cannot occur as modelled. The leg gathers events from every layer in window order, which is why it reports
the `$18`/`$19` rows as `$18` only — it is not skipping them, the product cannot produce them.

Every one of these is a **presentation-timing** fact about FFA's menu dispatcher, not a wrong rule. The
level-up *rules* (thresholds, rows, caps, confirmation, HP/MP formulas) were already exact, and the final
state agrees: level 2, stats `[3,4,2,3]`.

Event emission in the leg comes from owner state, never a tick table: `frame_setup` is the tick that
consumes a `WindowTransition`'s `setup_pending`; `frame_row` is a tick where `visible_row_count` grew on
that transition; `content_item` is any layer whose `visible_content_item_count` grew (tracked per layer,
because a chain hand-off resets the counter inside the tick); `close_step` is a tick that began `CLOSING`,
or began `HOLDING` and entered `CLOSING` in the same tick; `level_increment` and `growth_commit` come from
the progression owner's level and stat values.

**159/159 was the acceptance target, and it is now met** — see the resolution below.

## Resolution (2026-10-04) — 159/159, the menu dispatcher's ladder is ported

`tools/check_level_up_lifecycle_oracle.py` **exits 0 at 159/159 ordered events exact**, and its `--selftest`
still rejects all 22 mutations. The 88 events this issue recorded as "menu-dispatcher tick latencies" are
closed by `love/game/menu_dispatch_latency.lua`.

**The dispatcher runs one menu function per tick.** `gameStateMenu` (bank02 `$4860`) masks bit 7 off
`wMenuStateCurrentFunction` at `$4866`, indexes `gameStateMenuJumptable` (`$47c8`) and calls through
`callHL` (`$4874`). A function publishes its successor into `wMenuStateFunctionNew` (`$5877`) or the
current function (`setMenuStateCurrentFunction`, `$6c98`), and `jp_02_5922` (`$5945/$5948`) copies the
former into the latter at the **end** of the tick — so **every hop on a ladder is exactly one tick**.

One consequence gives the ladder its per-dialog geometry: a function ending by falling into
`jp_02_5877` keeps running past the publish, because `jp_02_5877` falls through into `call_02_5880`
(`$5880`, which writes `$17` into `wMenuStateCurrentFunction` at `$5890/$5892`) and that falls through
into `call_02_5895` (`$5895`, `windowPrintMenuText`'s dispatcher). So a dialog whose frame finishes on a
routine reaching `jp_02_5877` prints its first text row **on that same tick**, while one that only calls
`setMenuStateCurrentFunction` (`$4988`) and returns (`$498b`) spends the next tick on function `$2b`
first. That is `Latency.shares_frame_tick`, and it is why `$21` prints its first row on its eighth frame
row while the preview's `$1a` does not.

Ladders, each hop cited to the guest:

| prompt | hops | recovered |
| --- | --- | --- |
| `level_increment` | 4 | press → `$05` latch `call_02_56c9` (`$56c9`, whose `.jr_02_56f5` at `$56f5` spends a tick on `dec [wD860]` at `$56fa`) → `$05` → `$08` `call_02_4cf7` (`$4cf7`) → `increaseLevel` (`$5041`) → `$2e` `call_02_504f` (`$504f`) draws the growth message |
| `growth_message` | 1 | `windowWaitForAnyButton` (`$51d5`) writes `$81` = `windowInitMain` (`$4889`), whose `ld A,[wDialogType] / call drawWindow` (`$4898/$489b`) draws the selection's start on the next tick |
| `growth_preview` | 2 | `$05` latch → `$05` → `data_02_4c20` (`$4c20`) → `jp_02_4f19` (`$4f19`), whose four-row growth arithmetic draws its first `$12` row inside that tick |
| `growth_confirm` | — | sits on `$07` `call_02_4c64` (`$4c64`), 8 ticks of readiness before it takes A |
| `route_end` | — | also 8 ticks |

`level_increment`'s two-tick `$05` and the `$96`-tick fanfare hold are both consequences of
`dec [HL] / ret NZ` and `dec [wD860]` — a decrement that spends a tick before it falls through.

The attack side is ported too (`love/game/attack.lua`, `attack_runtime.lua`), so the session's dispatch
lifecycle is the guest's: `enter_attack_state` writes `$02` **before** the dispatch (`01:4a57-4a59`),
`finish_dispatch` is the single zero-survivor restore with the `$4a60` re-read guard, and the continuing
pass is gated on `$02` (`$4eb1/$4eb3`) and then runs unconditionally (`$4eca`), which is issue 0142's
whole content — a dispatch left with no live slot still completes.

### Three stale tests, and what each was actually asserting

The ladder correctly invalidated three pre-existing expectations. Each was **fixed to assert the guest's
behaviour, not loosened**:

1. `love/game/level_up_selftest.lua` asserted the level rose on the call that carried the press. It now
   asserts the opposite — that the press tick does **not** move the level — and that each effect lands
   inside the ladder's own tick budget, with the press pumped only once the prompt reports itself ready.
2. `love/game/level_up_window_selftest.lua` counted one printed text row per tick unconditionally. A tick
   can go on a dialog's frame instead, so the helper now skips frame ticks, requires at most one row per
   tick, and bounds the frame ticks so a window that never prints still fails. `$15`'s single row is passed
   as already printed, because the guest trace has its row and its last frame row both on **tick 222**.
3. `love/game/level_up_fanfare_selftest.lua` had the same immediacy assumption in its route walk.

**The preview's row count was read from the wrong counter, and that mattered.** `preview_rows_drawn`
starts at **1** because `jp_02_4f19` draws the first `$12` row inside the tick that opens the preview,
while `preview_visible_content_items` counts only the later rows. The guest prints **four** rows (ticks
292-295), which is one plus three. Both selftests now assert both counters and their sum, because
asserting either alone would be wrong — and one of them initially asserted four on the counter that
tops out at three.

### What the unit tests deliberately do not claim

`love/game/level_up_selftest.lua` asserts the budget, not the exact hop. I tried the exact form and
**removed it**: comparing the measured tick against `Latency.effect_ticks` is self-referential, because
that *is* the ladder's own hop count — moving an effect one hop earlier inside the ladder left the
assertion green. Which hop carries which effect is the ladder's claim, and only the guest can falsify it,
which is what the 159/159 differential does.

`0041`-style honesty applies here too: the ladder's *shape* is proved against the guest at 159/159; the
per-prompt hop indices are the recovered arithmetic those 159 events corroborate.
