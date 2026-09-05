---
id: 7
title: Cannot reach FFA gameplay with scripted input; name entry has no END cell
status: resolved
symptom: The game parks at wMainGameState $0f / flags $0e (name entry) forever; START, B and SELECT all leave it unchanged
tags: autopilot,testing,name-entry
created: 2026-08-06
updated: 2026-09-05
---

**What was ruled out (do not re-test):**

- START, B, SELECT pressed at name entry: no state change.
- Navigating to the grid's last cell and pressing A: the `<SPEL>` glyph in `nameEntryInputOptions` (bank02, 9x9 grid) is a **heart/spell character usable in names**, NOT an END marker. Pressing A there types it.
- Long button holds move the cursor several cells because menus auto-repeat (`wMenuSelectionMoveRepeatDelay`). Use short taps (~3 frames); `--press B@FRAME:HOLD` exists for this.
- Name length caps at 4 (`wNameEntryNameLength`, `inc A / cp A,$05`); filling it does not auto-confirm.

**Resolution (verified 2026-09-05):** the source `processWindowInput` handler confirms a non-empty
name on START, and the state-driven autopilot now enters a first-cell name, confirms both source
name pages, and reaches gameplay. It does not treat the `<SPEL>` cell as an END marker.

`--load-sav` / `--load-state` remain useful for other diagnostics, but are no longer required to
reach gameplay from a fresh boot.
