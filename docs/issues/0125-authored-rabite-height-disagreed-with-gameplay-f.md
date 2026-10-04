---
id: 125
title: Authored Rabite height disagreed with gameplay floor
status: resolved
symptom: The first native Rabite started at Y 3.0 while the authoritative authored floor at its X/Z position was 0.0, so its first real movement dropped it three world units.
tags: love,native-game,npc,authored-world,floor,s016
created: 2026-08-30
updated: 2026-10-04
---

## Root cause

NativeNpcRoster._create_runtime_slot checked only that floor_for_step returned a value. It never required the hand-authored actor Y coordinate to equal that authoritative floor, and native-actors.txt carried a stale 3.0 height for object 7.

## Resolution

Object 7 now starts at Y 0.0, the measured floor. NativeNpcRoster.validate_authored_floor rejects missing floors and any Y/floor disagreement before actor creation. The roster self-test distinguishes matching and stale heights, and the production 98-check session passes with the corrected actor.

## LÖVE product status (2026-09-30)

`love/game/room_npc_spawns.lua`/`room_npc_roster.lua` do not yet validate an authored actor Y against the measured support floor.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04)

`love/game/room_npc_roster.lua` no longer trusts an authored actor Y at all. It **derives** it from the
measured support floor and **refuses** when there is none:

```lua
position.y = world:floor_at(position)
if position.y == nil then return { ok = false, error = "source NPC has no authored floor" } end
```

So a stale hand-authored height cannot survive into a spawned actor — the failure mode this issue recorded
(object 7 starting at Y 3.0 against a measured floor of 0.0, so its first movement dropped it three world
units) is now structurally impossible rather than corrected once. Related: all 14 authored plateau heights
were re-verified against the recovered AoM calibration at delta 0.
