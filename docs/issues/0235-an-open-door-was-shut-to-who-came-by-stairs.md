---
id: 235
title: An open door was shut to the hero who came by stairs
status: fixed
symptom: Coming up the stairs into a tower room, the hero cannot leave by its open side door until the room is entered another way.
tags: love,world,door,room-load,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A load from another map opens the far half of the entered room's open doorways (`RoomSession:open_far_side`), and
`WorldMapInstall.install` then draws the whole map afresh and closes them again. Only a neighbour whose own door on that side is a
shut one or a secret wall was affected: 0B(5,6) beside the stairs of 0B(4,6). `tools/play_story.lua` found it.

## Fix

`love/app/room_load.lua` draws the entered room once more after the map is installed. `love/app/room_door_selftest.lua` comes up
those stairs and walks out east; it fails without the fix.
