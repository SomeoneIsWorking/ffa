---
id: 114
title: Port FFA progression thresholds and level-up choice state
status: resolved
symptom: Native XP rewards saturate but never compare FFA's next-level threshold or enter the four-choice stat upgrade flow.
tags: love,progression,level-up,S010,S016
created: 2026-08-30
updated: 2026-10-04
---

## Root cause

`FfaProgressionState.add_experience` only owns bounded storage. The native runtime does not decode `xpPerLevelTable`, track the evidenced next threshold, or compose FFA's level-up stat choice and HP/MP recomputation boundary.

## Evidence target

Ground the table, comparison, level cap, four stat-choice rows, and committed HP/MP formulas in the byte-identical FFA disassembly and a supplied-ROM decoder test. Exercise the shipping progression implementation rather than a test-only copy.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Claim C117 grounds the exact threshold index, 101-entry table, four growth rows, confirmation order, caps, formulas, and fill behavior. The validated-ROM decoder, modal owner, overlay, AP/DP refresh, and production XP-16 Power path now pass focused mutation tests and the complete repository gate. Remaining enemy XP dispatch, live guest differential, and original window/music timing are explicitly tracked as the re-partial love-level-up frontier gap rather than hidden in this resolved atomic issue.

## LÖVE product status (2026-09-30)

The rules are ported (`love/assets/progression.lua`, `love/game/level_up.lua`), but the bounded guest lifecycle oracle cannot run — issue 0150.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Partial resolution (2026-10-04) — the oracle now runs; it is 71/159, not 160/160

The rules were already ported and exact. What changed is that the lifecycle differential **can now run at
all**: `love/oracle/level_up_lifecycle.lua` exists and `tools/check_level_up_lifecycle_oracle.py` drives it
against the retained guest producer.

It is exact on the **first 71 of 159 ordered events**, and that prefix covers the whole level-up flow the
threshold/choice rules touch — the `$21` fanfare block (21/21), `$12`, `$13`, `$14` and `$1a`. The final
state already agrees with the guest: **level 2, stats `[3,4,2,3]`, all five input stages**.

The remaining 88 events are **menu-dispatcher tick latencies**, not wrong rules: press→level-increment is
3 ticks in the guest (fn `$03`→`$05`→`$08`) where `LevelUp` has 0; press→growth-commit is 8 ticks where it
has 0; the preview window starts at press+2 rather than press+1; `$15`'s content item shares tick 222 with
its handoff. One structural gap: the guest alternates `$18`/`$19` one row per tick because two layers are
open at once, and the native window never opens two transitioning layers. **159/159 is still the acceptance
target** and porting those latencies is separate RE — recorded, not faked (issue 0150).


## Resolution (2026-10-04) — the oracle runs, and it is 159/159

The rules were always ported and exact. The lifecycle differential now runs and is **159/159 ordered events
exact** against the guest, closing the 88 events this issue recorded as unresolved menu-dispatcher
latencies (see issue 0150). The final state agrees exactly: level 2, stats `[3,4,2,3]`, all five input
stages, 343 ticks on both sides.
