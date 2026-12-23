---
id: 198
title: The bed at Kett's mansion did nothing
status: resolved
symptom: Stepping onto the bed in 03(3,0) held the player back and never started the night in which the girl vanishes.
tags: love,story,scripts,S007
created: 2026-12-23
updated: 2026-12-23
state-items: S007
---

## Cause

The night cuts to map $0F room (5,5), a wholly black room that no stage is built for. `RoomTouch.is_open` holds the player back from any
script that loads an unbuilt room. `tools/play_story.lua` found it.

## Fix

A room shown as a picture (`love/app/picture_room.lua` `shows`) counts as present. `love/app/room_touch_selftest.lua` checks that all
502 touch scripts of the game are open.
