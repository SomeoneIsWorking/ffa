---
id: 229
title: Touching the crack of a secret wall stopped the game for good
status: fixed
symptom: In 08(2,7), with the room's first creature dead, the hero walked against the crack in the wall and the game took no button any more.
tags: love,story,script,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

The crack's script (0D:5D3D) deletes the room's first creature. The creature was gone, and the remake waited at that instruction for ever, on
the belief that FFA does. FFA goes on: nothing after 00:2871 looks at what destroyNPC answers.

## Fix

`love/game/script_npc_movement.lua`: deleting an empty record is done at once.

## Test

`love/game/script_npc_movement_selftest.lua`, check 9, which held the wrong rule before. Found by the scripted player (plan 0192).
