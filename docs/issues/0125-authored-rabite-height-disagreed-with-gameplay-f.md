---
id: 125
title: Authored Rabite height disagreed with gameplay floor
status: resolved
symptom: The first native Rabite started at Y 3.0 while the authoritative authored floor at its X/Z position was 0.0, so its first real movement dropped it three world units.
tags: godot,native-game,npc,authored-world,floor,s016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

NativeNpcRoster._create_runtime_slot checked only that floor_for_step returned a value. It never required the hand-authored actor Y coordinate to equal that authoritative floor, and native-actors.txt carried a stale 3.0 height for object 7.

## Resolution

Object 7 now starts at Y 0.0, the measured floor. NativeNpcRoster.validate_authored_floor rejects missing floors and any Y/floor disagreement before actor creation. The roster self-test distinguishes matching and stale heights, and the production 98-check session passes with the corrected actor.
