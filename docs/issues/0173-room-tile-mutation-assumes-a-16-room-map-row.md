---
id: 173
title: sSET_ROOM_TILE indexes rooms with a fixed 16-room map row
status: resolved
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

## Reproduction

In Topple 0E(0,1) tile (7,1) is `$1d` (not open land) on a cell the authored world blocks. The 16-room
row read 0E(0,2)'s `$18` there, which is open land, so writing `$00` over it was accepted and lifted
the closure instead of being refused.

## Resolution

`Mutation.apply` reads the previous tile through `MapArt.room`, the map-width room index
(`MapHeader.room_index`), the same lookup `RoomArtRuntime:set_tile` and `MetatileAttributes.word` use.
`love/game/actor_walkability_selftest.lua` `check_narrow_map_mutation` decodes map $0E from the ROM,
refuses the `$00` write at 0E(0,1) (7,1) and lands a closing write at (8,3); the refusal check fails
on the previous tree.

Sweep: no other LÖVE owner indexes rooms with a fixed row. `room_cleared_history.lua`'s
`(x << 4) | y` and the touch trigger's `(Y << 4) | X` are guest byte encodings, not room indexes.
