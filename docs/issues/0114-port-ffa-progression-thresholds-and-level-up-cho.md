---
id: 114
title: Port FFA progression thresholds and level-up choice state
status: resolved
symptom: Native XP rewards saturate but never compare FFA's next-level threshold or enter the four-choice stat upgrade flow.
tags: godot,progression,level-up,S010,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

`FfaProgressionState.add_experience` only owns bounded storage. The native runtime does not decode `xpPerLevelTable`, track the evidenced next threshold, or compose FFA's level-up stat choice and HP/MP recomputation boundary.

## Evidence target

Ground the table, comparison, level cap, four stat-choice rows, and committed HP/MP formulas in the byte-identical FFA disassembly and a supplied-ROM decoder test. Exercise the shipping progression implementation rather than a test-only copy.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Claim C117 grounds the exact threshold index, 101-entry table, four growth rows, confirmation order, caps, formulas, and fill behavior. The validated-ROM decoder, modal owner, overlay, AP/DP refresh, and production XP-16 Power path now pass focused mutation tests and the complete repository gate. Remaining enemy XP dispatch, live guest differential, and original window/music timing are explicitly tracked as the re-partial godot-level-up frontier gap rather than hidden in this resolved atomic issue.
