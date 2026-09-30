---
id: 137
title: Native level-up skips FFA window lifecycle
status: open
symptom: The native level-up fanfare, growth selection, and confirmation windows appear and disappear atomically instead of following FFA's ordered setup, row-draw, row-restore, and fullscreen transitions
tags: love,level-up,window,timing,presentation,S006,S016
created: 2026-09-04
updated: 2026-09-30
state-items: S006,S016
---

State: S006, S016. Root cause: the first native transaction collapsed bank02's table-driven menu
dispatcher into fanfare/select/confirm phases. That advanced the level at threshold detection and
made every later window an atomic overlay choice, losing the source's intervening status, input,
replacement, restoration, redraw, and dismissal states.

### Progress (2026-09-04)

The byte-identical bank02:`$49f7-$4a76` path is now represented through the existing shared
`FfaWindowTransition`: dialog `$21` performs one setup tick, eight top-to-bottom row draws, its full
`$96`-tick hold, close setup on the final hold tick, and eight top-to-bottom restores. The overlay
draws the reported row suffix/prefix over the live world and reveals text only once the frame is
complete, then removes each line only when close restoration reaches its source row. Focused state
tests cover every one of the 16 row boundaries and the production session still completes the
XP-16/Power transaction while gameplay remains paused.

The recovered bank02:`$48a9-$504e,$531c-$5398` continuation is now owned by
`FfaLevelUpWindowSequence`. It opens `$12/$13/$14/$1a/$15` in source-table order (`$1a` remains
borderless), waits at `$15`, and increments the level only after that input. Dialog `$17` then has
its own any-button gate before `$18`; `$19` opens for confirmation, restores six rows on No, and a
Yes commit redraws the five status panes before final dismissal. The overlay consumes the ordered
layer view, including AP/DP from the session's current combat projection. A sequence
discriminator covers every setup/draw/restore boundary, the level-up owner covers both No and Yes
paths, and a separate real-ROM production-scene regression proves the whole XP-16 Power transaction
without growing the general session test.

The byte-identical `windowInitContents`/`windowPrintMenuText` dispatcher at
bank02:`$5880-$5b8b,$7693-$7734` establishes that each configured logical content item is drawn on
its own later menu tick. `FfaWindowContentTransition` now owns that shared rule. Dialog `$21` prints
three items before starting its `$96` hold; the fullscreen records print 4/1/5/2/1 items for
`$12/$13/$14/$1a/$15`, 2/4 for `$17/$18`, and two actual Yes/No entries for `$19`. The overlay
reveals only the items written so far and no longer fabricates an `APPLY <choice>?` prompt absent
from `$19`'s pointer table. The 191-check sequence discriminator now covers every content boundary
too, and the 44-check level-up state test covers `$21`'s three-item pre-hold cadence plus staged
preview ownership across confirmation rejection.

Instrument I037 now invokes the real byte-identical guest route through SameBoy and the shipping
the LÖVE session through its production owners. The bounded five-input Power route matches all 160
ordered frame-setup, row, content, close, level, growth, and completion events. That observation
also corrected two source-reading errors: `$21/$17/$18/$19` start content on the final frame-row
tick, and accepting a growth choice refreshes four `$12` status items plus borderless `$1a` before
opening `$19`; Yes commits at `$531c` and immediately starts the final status redraw without closing
`$19`. Removing one preview-refresh event is rejected.

### Resolution (2026-09-04)

`FfaLevelUpState` emits the source `$1c` temporary request at fanfare start and a restore transition
when dialog `$21` finishes closing. `FfaNativeAudio` streams decoded music through shared DMG
pulse/wave oscillators. The production real-ROM level-up test and I037 runner seed track `$07`,
observe queued nonzero `$1c` PCM, and restore `$07` at the guest-matched boundary.

## LÖVE product status (2026-09-30)

The `$21` fanfare window has no LÖVE owner and `love/game/level_up_window.lua` synthesizes stale `$12` rows at the preview handoff: issue 0150.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.
