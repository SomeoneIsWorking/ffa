---
id: 136
title: Native windows do not share FFA row transitions
status: resolved
symptom: Native messages appear and disappear atomically, while status-window closing drops the bottom row first instead of restoring covered rows from the top
tags: godot,window,timing,presentation,S006,S016
created: 2026-09-04
updated: 2026-09-04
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
