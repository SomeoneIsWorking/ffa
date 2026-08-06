---
id: 7
title: Cannot reach FFA gameplay with scripted input; name entry has no END cell
status: open
symptom: The game parks at wMainGameState $0f / flags $0e (name entry) forever; START, B and SELECT all leave it unchanged
tags: autopilot,testing,name-entry
created: 2026-08-06
updated: 2026-08-06
---

**What was ruled out (do not re-test):**

- START, B, SELECT pressed at name entry: no state change.
- Navigating to the grid's last cell and pressing A: the `<SPEL>` glyph in `nameEntryInputOptions` (bank02, 9x9 grid) is a **heart/spell character usable in names**, NOT an END marker. Pressing A there types it.
- Long button holds move the cursor several cells because menus auto-repeat (`wMenuSelectionMoveRepeatDelay`). Use short taps (~3 frames); `--press B@FRAME:HOLD` exists for this.
- Name length caps at 4 (`wNameEntryNameLength`, `inc A / cp A,$05`); filling it does not auto-confirm.

**Known but unexplored:** the name is written to `wSRAMSaveHeader` ($d7a7). The confirm path likely lives near `windowNamingEntryAddLetter` (bank02:52c6) / `getSelectedMenuIndexes` (bank02:57b0) — RE that rather than guessing more buttons.

**Workaround now available:** `--load-sav` / `--load-state`. Reach gameplay once by hand and freeze it as a fixture.
