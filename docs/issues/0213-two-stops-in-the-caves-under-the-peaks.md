---
id: 213
title: A creature without a missile, and a touch in a doorway, stopped the game
status: fixed
symptom: In 0D(1,6) the game ended with "projectile type is outside the decoded FFA table". In the doorway between 0C(1,2) and 0C(1,3) it ended with "script-on-touch player snap has no authored floor".
tags: love,npc,collision,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

- A creature may take the action that throws a missile though it has none: its type is `$FF`, and `spawnProjectile` (09:4239)
  makes nothing of that. The game asked for it all the same.
- A hero met by a snowman or a person in a doorway is set on the 8px grid. Its nearest place there may lie past the room's
  edge, where the room has no floor.

## Fix

- `NpcAction` asks for no missile of type `$FF`.
- `ObjectTouch` leaves the hero where it stands when the grid's place is outside the room.

## Test

`love/game/npc_action_family_selftest.lua` and `love/app/quest_area_selftest.lua`. Found by the scripted player (plan 0192).
