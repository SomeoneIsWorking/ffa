---
id: 4
title: SameBoy Core reads stdin as debugger commands during GB_run_frame
status: resolved
symptom: A headless run prints 'Program is running, use interrupt to stop execution.' and consumes stdin
tags: sameboy,gb,gotcha
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** not a fault in the game. `GB_run_frame` calls `GB_debugger_handle_async_commands` (gb.c:1217), whose default `async_input_callback` does a `getline` on **stdin** and executes the result as a debugger command. On EOF it returns "c" (continue), which prints that line once and then disables itself.

**Fix:** `GB_set_async_input_callback(gb, nullptr)` in the Machine constructor. Public API, no submodule change.

**Rejected:** compiling the debugger out with `GB_DISABLE_DEBUGGER`. The debugger is worth keeping for RE work; the problem was only that its *default frontend* drives it from stdin, which is right for SameBoy's CLI and wrong for a game.
