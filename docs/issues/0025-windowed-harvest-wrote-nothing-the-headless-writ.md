---
id: 25
title: Windowed harvest wrote nothing: the headless write block ran first and returned
status: resolved
symptom: A windowed --harvest run printed "no rooms were observed — harvested NOTHING" and exited before the window ever opened
tags: app,harvest,bug
created: 2026-08-06
updated: 2026-08-06
---

Cause: --harvest used to imply --headless. When that was removed so a person could harvest while playing, the ORIGINAL headless write block kept running unconditionally. In windowed mode the batch loop does zero frames, so that block found an empty harvest, errored and returned 1 — before the window block below it.

Fix: guard the first write with opts.headless. The windowed path has its own write after the session ends.

Worth noting how it presented: the error message was accurate and the code that should have run looked correct on inspection. What identified it was reading the FULL output and noticing the run ended before any SDL line — the grep I first used hid exactly the lines that would have shown the window never opened.
