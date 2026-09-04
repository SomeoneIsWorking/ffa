---
id: 137
title: Native level-up skips FFA window lifecycle
status: investigating
symptom: The native level-up fanfare, growth selection, and confirmation windows appear and disappear atomically instead of following FFA's ordered setup, row-draw, row-restore, and fullscreen transitions
tags: godot,level-up,window,timing,presentation,S006,S016
created: 2026-09-04
updated: 2026-09-04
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
layer view, including AP/DP from the session's current combat projection. A 136-check sequence
discriminator covers every setup/draw/restore boundary, the level-up owner covers both No and Yes
paths, and a separate real-ROM production-scene regression proves the whole XP-16 Power transaction
without growing the general session test.

Remaining before resolution: recover/verify any source content-print cadence hidden between frame
transitions, reproduce the level-up music switch/restore, and add a live guest-vs-native lifecycle
differential. Static source control flow grounds the order above, but it is not being mislabeled as
live differential evidence.
