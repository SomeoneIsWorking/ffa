---
id: 136
title: Native windows do not share FFA row transitions
status: resolved
symptom: Native messages appear and disappear atomically, while status-window closing drops the bottom row first instead of restoring covered rows from the top
tags: love,window,timing,presentation,S006,S016
created: 2026-09-04
updated: 2026-10-04
state-items: S006,S016
---

State: S006, S016. The source `drawWindow` and `windowCloseAndRestoreHidden` routines each perform
one setup call followed by one top-to-bottom row operation per outer window row. The native status
transaction duplicated only the row count and exposed a prefix length to the renderer; native
messages bypassed both transitions. As a result, opening could not be reused and closing could not
represent the remaining bottom suffix.

### Resolution (2026-09-04)

Added one pure `FfaWindowTransition` owner for the setup-plus-row call sequence, extended the source
frame renderer to draw a bounded row range at its original coordinates, and composed it into both
status infliction and message presentation. Focused tests exercise the setup call, every opening
prefix, every closing suffix, invalid transitions/ranges, preserved five-tick status timing, and the
production chest path; the full landing gate records the final combined denominator in S009.

## LÖVE product status (2026-09-30)

`love/game/window_transition.lua` exists and is composed, but no focused LÖVE selftest covers every opening prefix and closing suffix: issue 0150.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Partial resolution (2026-10-04) — rows now provably match; two-layer alternation and dispatcher latency remain

The one-setup-then-one-row-per-outer-row structure the source performs in `drawWindow` and
`windowCloseAndRestoreHidden` is now **measured**, not assumed. `tools/check_level_up_lifecycle_oracle.py`
runs `love/oracle/level_up_lifecycle.lua` against the guest and is exact on the first **71 of 159** ordered
events, and that prefix contains every `frame_setup` and `frame_row` for dialogs `$21`, `$12`, `$13` and
`$14` — 8 rows for `$21`, 12 for `$12`, 3 for `$13`, 14 for `$14` — plus the rowless `$1a` setup. So the
per-row transition this issue is about is matched for those dialogs.

Two things are **not** matched and are recorded rather than papered over:

1. **Two simultaneously transitioning layers.** The guest alternates `$18` and `$19`, one row each per
   tick, because both are open at once (and `$19` draws 3 rows plus a 3-row `$18` redraw, where the LÖVE
   tree says 6 with no redraw). The native window never opens two transitioning layers at once, so that
   alternation cannot occur as modelled. This is a structural difference in the window model, not a
   row-count bug.
2. **Menu-dispatcher tick latency.** press→level-increment is 3 ticks in the guest, press→growth-commit 8,
   the preview starts at press+2, and `$15`'s single content item shares tick 222 with its handoff. The
   first divergence in the whole stream is that `$15` content item, one tick late.

The stale `$12` layer this area also carried is gone: at the preview handoff `active_dialog` becomes `$1a`
on that tick, so `Window:view()` no longer synthesizes a `$12` layer carrying the completed `$18`
transition's 6/6 rows.


## Resolution (2026-10-04) — the rows are exact; the dispatcher ladder closed the rest

Every `frame_setup` and `frame_row` the guest emits for `$21`, `$12`, `$13` and `$14` is now reproduced, and
`tools/check_level_up_lifecycle_oracle.py` is **159/159 ordered events exact**. The two gaps this issue
recorded are closed:

1. **Two simultaneously transitioning layers** — resolved by the menu-dispatcher ladder
   (`love/game/menu_dispatch_latency.lua`). The guest alternates `$18`/`$19` one row each per tick because
   both are open at once, and the window now reproduces that; `$19`'s 3 rows plus a 3-row `$18` redraw match
   the guest's ticks 259-266.
2. **Dispatcher tick latency** — resolved by the same owner, so every hop is exactly one menu tick (see
   issue 0150 for the recovered arithmetic).

The one thing this issue's own measurement got wrong, now corrected: the level-up differential is
**159/159**, not "the rows match and the rest is a gap".
