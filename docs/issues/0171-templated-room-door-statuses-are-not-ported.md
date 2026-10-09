---
id: 171
title: Door statuses of templated rooms are not ported
status: open
symptom: In a templated map (wMapEncodingType != 0) the LÖVE session never consults wDoorStates, so a door that the guest opens, locks or shuts on a move runs nothing.
tags: love,room,scripts,doors,maps
created: 2026-10-09
updated: 2026-10-09
state-items: S017
---

## Guest behaviour

After a player move, `00:07E0` calls `getDoorStatus` `00:23B9`. It returns at once when
`wMapEncodingType` is 0 (maps `$00` and `$0E` are not templated). Otherwise
`checkMovingInPossibleDoorLocation` `00:2385` tests the move against the door positions, reads the
door's entry of `wDoorStates`, and `runScriptAndStopKnockback` `01:51BB` runs the status's script.
Statuses seen: 0, 1, 2, 5, 9, 13; the return tables have 4, 8 and 12 entries.

## Gap

No LÖVE owner holds `wMapEncodingType`, `wDoorStates` or the door positions, and
`love/app/room_touch.lua` runs only the SCRIPT_AT_POS half of a move. The Topple walk-in needs none
of it (issue 0170); dungeon maps will.

## Proper fix

Decode the templated map's door table with the map header owner, give `wDoorStates` a session
owner, and call the door check from the same after-move seam as `RoomTouch.after_move`, with a
selftest against an oracle trace in a templated map.
