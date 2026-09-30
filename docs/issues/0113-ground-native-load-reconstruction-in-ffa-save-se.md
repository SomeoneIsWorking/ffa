---
id: 113
title: Ground native load reconstruction in FFA save semantics
status: open
symptom: Native load restores durable player state but leaves the already-running authored NPC roster in its current transient state, while project state incorrectly describes the gap as NPC runtime persistence.
tags: love,save,persistence,re,s016
created: 2026-08-30
updated: 2026-09-30
---

## Root-cause question

Determine which FFA state is actually persisted and which state is reconstructed on load before
changing the native schema or lifecycle. The bank 02 save path writes four explicit WRAM ranges
(49 + 50 + 16 + 8 bytes) and the load path synthesizes a room-load script; live NPC objects and the
two-byte random state are not in those ranges.

## Evidence target

Map the exact ranges and the eight-byte room-resume record, prove that live actor runtime and RNG
state are outside the save set, then make native load rebuild transient room state from the current
RNG while restoring only durable save fields. Add a regression through the shipping session boundary
and correct project-state wording.

### Resolution (2026-08-30)
Claim C116 proved the persistence assumption backwards: FFA saves 123 durable payload bytes plus a terminator, excludes RNG/Will/NPC/projectile runtime, and reconstructs the room on load. Native schema v3 now excludes those transient fields; the session retains current RNG and Will subpoint, resets charge to 1, recreates all authored actors through the shared spawn path, clears projectiles, and uses a non-reconstructing rollback seam. Focused real-ROM checks pass.

## LÖVE product status (2026-09-30)

Claim C116 is restored; the LÖVE durable/transient split has no live guest differential — issue 0149.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.
