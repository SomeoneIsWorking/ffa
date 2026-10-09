---
id: 168
title: The LÖVE session holds only map $00 as an authored world
status: open
symptom: A script load to any map but $00 (every interior, cave, town and map 01) puts the session offstage, a dark frame naming the guest map and room, until a load returns to map $00.
tags: love,world,maps,room-load,S004,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S004, S017
---

## What exists

The session's location is explicit: `RoomSession.location = { map, room, offstage }`
(`love/app/room_session.lua`), set by every activation and every `$F3`/`$F4` load (issue 0156).
`RoomSession:authors(location)` asks the world `Terrain:has_room(map, room)`, and anything it does not
hold is offstage. `love/world/terrain.lua` reads `<map>-<x>-<y>.terrain` and now refuses a terrain
file for any map other than `Terrain.MAP` (`$00`) by name instead of ignoring it.

## What adding a second map needs

Terrain files for another map are not enough. The map-$00 assumptions are code, not data:

- `love/world/terrain.lua` is one connected map space (`room * 10`, `room * 8`) with one spawn and one
  `00-map.terrain`; a second map needs its own world instance keyed by map, and `App.world` becomes the
  current map's world.
- `love/assets/map00_room_scripts.lua` decodes only the bank $05 room table; other maps' headers are at
  `08:4000` (`MAP_HEADER`, 11 bytes), and encoding-1 maps (`02`-`06`, `08`-`0D`) build rooms from a
  template plus door bytes.
- `love/assets/map00_art.lua` and `love/assets/map00_collision.lua` decode map $00's art and metatile
  attributes; `RoomArtRuntime` and `RoomTileMutation` take them as the only map.
- `love/world/props.lua`, `data/diorama/native-props.txt` and `native-actors.txt` place map-$00 things.
- `RoomSession` keys room records by `room.z * 16 + room.x`; maps are 8x8, 16x2, 7x8 and others
  (docs/world-graph.md, Maps).
- Saves store a map-$00 position only (`love/game/session_snapshot.lua`), which is why saving refuses
  offstage.

## Proper fix

A world registry keyed by guest map, each entry composing its terrain, art, collision, room scripts and
props, with the session's location choosing the active one. The offstage rule then stays as it is: a
location the registry does not hold.

## Comparison-baseline delta

Until then, every room the original shows on another map is the offstage frame in the port.
