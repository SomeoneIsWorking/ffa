---
id: 173
title: sSET_ROOM_TILE indexes rooms with a fixed 16-room map row
status: open
symptom: On a map narrower than 16 rooms (Topple, map $0E, is 8x8) sSET_ROOM_TILE reads the previous metatile of the wrong room, so its open/closed verdict can be wrong.
tags: love,room,scripts,maps
created: 2026-10-09
updated: 2026-10-09
state-items: S017
---

## Cause

`love/game/room_tile_mutation.lua:Mutation.apply` reads the previous tile from
`art_runtime:current().rooms[room.z * MAP_WIDTH + room.x + 1]` with `MAP_WIDTH = 16`, a second room
index beside `MapArt.room` (`love/assets/map_art.lua`), which uses the map's own width.
`RoomArtRuntime:set_tile` already uses `MapArt.room`, so the art write is right and only the
verdict reads the wrong room.

## Proper fix

Read the previous tile through `MapArt.room` and add a selftest that mutates a room with `z > 0` on
an 8-room-wide map.
