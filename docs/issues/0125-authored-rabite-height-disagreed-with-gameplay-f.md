---
id: 125
title: Authored Rabite height disagreed with gameplay floor
status: open
symptom: The first native Rabite started at Y 3.0 while the authoritative authored floor at its X/Z position was 0.0, so its first real movement dropped it three world units.
tags: love,native-game,npc,authored-world,floor,s016
created: 2026-08-30
updated: 2026-09-30
---

## Root cause

NativeNpcRoster._create_runtime_slot checked only that floor_for_step returned a value. It never required the hand-authored actor Y coordinate to equal that authoritative floor, and native-actors.txt carried a stale 3.0 height for object 7.

## Resolution

Object 7 now starts at Y 0.0, the measured floor. NativeNpcRoster.validate_authored_floor rejects missing floors and any Y/floor disagreement before actor creation. The roster self-test distinguishes matching and stale heights, and the production 98-check session passes with the corrected actor.

## LÖVE product status (2026-09-30)

`love/game/room_npc_spawns.lua`/`room_npc_roster.lua` do not yet validate an authored actor Y against the measured support floor.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.
