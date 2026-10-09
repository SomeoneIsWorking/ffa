---
id: 182
title: Walking into a class-$8x NPC did not talk, push or face it
status: resolved
symptom: The player walked through villagers and salesmen; no NPC talk script ever started.
tags: love,npc,scripts,collision,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Reproduction

In 02(0,0) stand at (112,80) under the salesman and hold north: the guest runs script_0260 with
A = $08, C = $81; the LÖVE session walked into him.

## Cause

`love/app/chest_session.lua:try_touch` handled only death chests (`open_script_index`), resolved the
contact by moving the player (`love/game/player_script_touch.lua:resolve`, matching neither 03:4574 nor
01:5010), and source NPCs, which carry their script at NPC data +$14, were skipped.

## Resolution

- `love/game/player_script_touch.lua` holds the rules: `overlaps` (02:4244), `decide` (03:4574's
  push-or-script tree) and `face_off` (01:5010).
- `love/app/object_touch.lua` runs them after the player's move for the human, unhurt player when no
  script runs: a push moves the object and the scan continues; a script snaps the player, refuses the
  move, relocates the object and starts its script (a death chest's on the chest runner, an NPC's as a
  room story); on an idle or blocked move only the face-off happens.
- `ChestSession` now only runs the chest script it is handed.

## Tests

- `love/game/player_script_touch_selftest.lua`: head-on talk, idle/diagonal/crossing pushes, face-offs.
- `love/app/shop_talk_selftest.lua`: the salesman talk through App:update.
- `love/app/topple_interiors_selftest.lua` now meets a villager by the inn door; its walks finish the
  talk and set the villager aside.

Remaining gaps are issue 0183.
