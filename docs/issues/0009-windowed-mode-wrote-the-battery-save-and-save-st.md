---
id: 9
title: Windowed mode wrote the battery save and save state BEFORE the session
status: resolved
symptom: After playing to in-game, ffa.state contained a freshly-reset machine (LCD off, WRAM noise, HP 40/30864) and ffa.sav was all $ff
tags: app,saves,bug
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** the `--save-sav` / `--save-state` blocks in main ran on the way to opening the window, i.e. before a single frame was played. The Window already saves at exit; the early write clobbered nothing on the first run but produced a useless state file.

**Fix:** those blocks are headless-only now. In windowed mode the Window owns saving, at exit.

**Note:** an all-$ff .sav is also what you get legitimately if you never use the in-game save menu — FFA writes SRAM only when the player saves. Do not read $ff as proof of this bug.
