---
id: 6
title: Frame-timed autopilot cannot clear FFA's name-entry screen
status: open
symptom: Mashing START at name entry alternately ends and re-enters it; mashing A types letters into the name ('Boy AAAA')
tags: autopilot,testing
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** a frame-timed input script has no idea which screen is up, and the same button means different things per screen. Tuning frame numbers until one playthrough works produces a script that rots silently the next time anything shifts timing.

**Current scope (verified):** `--autopilot` drives title -> New Game -> the opening story sequence. It does NOT reach the overworld, and says so at frame 400 rather than pretending.

**Proper fix:** drive input from game state (wMainGameState / wMapNumber), i.e. the `state-view` step on the RE frontier. Do not chase frame numbers.
