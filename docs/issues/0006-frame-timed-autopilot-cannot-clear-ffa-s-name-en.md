---
id: 6
title: Frame-timed autopilot cannot clear FFA's name-entry screen
status: resolved
symptom: Mashing START at name entry alternately ends and re-enters it; mashing A types letters into the name ('Boy AAAA')
tags: autopilot,testing
created: 2026-08-06
updated: 2026-09-05
---

**Cause:** a frame-timed input script has no idea which screen is up, and the same button means different things per screen. Tuning frame numbers until one playthrough works produces a script that rots silently the next time anything shifts timing.

**Resolution (verified 2026-09-05):** `src/probe/autopilot.{h,cpp}` binds `wDialogType`,
`wNameEntryNameLength`, and `wMainGameState`, pulses the source A/START actions until the ROM
reports acceptance, and handles both Boy and Girl name pages. A real 12,000-frame run now reaches
the settled map $01 room (4,7) with `wMainGameState=$00`; the focused synthetic test covers binding,
debounce pulses, page repetition, and dismissal.

The old frame-only opening script remains source-timed only for the authored title/new-game
presentation; name entry is state-driven and no longer depends on a guessed frame.
