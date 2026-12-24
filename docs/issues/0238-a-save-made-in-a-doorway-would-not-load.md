---
id: 238
title: A save made in a doorway would not load once its door was shut
status: fixed
symptom: Loading a save whose hero stands in a doorway fails with "save location is not walkable ground in the authored world" when that map was visited since.
tags: love,save,door,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A load checks the saved place against the map as it is drawn at that moment, and a map visited earlier has its doors drawn shut. Only
after that check would the load open the door the hero stands in (`RoomDoor.restore_doorway`). `tools/play_story.lua`, which now loads
its save when a chapter goes wrong, found it.

## Fix

`love/game/session_snapshot.lua` takes a doorway as a place to stand. `love/app/room_door_selftest.lua` loads such a save from another
map; it fails without the fix.
