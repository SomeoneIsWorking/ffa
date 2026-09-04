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

State: S006, S016. `LevelUpState` currently models only the 150-tick fanfare delay and input phases,
while `NativeLevelUpOverlay` draws every window in each phase at full height. The byte-identical FFA
source instead opens the `$21` recovery message through `drawWindow`, holds it for `$96` ticks,
restores its covered rows through `windowCloseAndRestoreHidden`, switches to the fullscreen status
presentation, and opens the subsequent level-up windows through the same row-at-a-time machinery.
The exact multi-window order and dismissal route must be recovered before the shared transition owner
can be composed into level-up without inventing timing.

### Progress (2026-09-04)

The byte-identical bank02:`$49f7-$4a76` path is now represented through the existing shared
`FfaWindowTransition`: dialog `$21` performs one setup tick, eight top-to-bottom row draws, its full
`$96`-tick hold, close setup on the final hold tick, and eight top-to-bottom restores. The overlay
draws the reported row suffix/prefix over the live world and reveals text only once the frame is
complete, then removes each line only when close restoration reaches its source row. Focused state
tests cover every one of the 16 row boundaries and the production session still completes the
XP-16/Power transaction while gameplay remains paused.

Remaining: recover and implement the exact fullscreen `$12/$13/$14/$1a/$15/$17/$18/$19` ordering,
its intermediate input gates, cancellation/restoration route, and music transition before resolving
this issue.
