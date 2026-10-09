---
id: 168
title: The LÖVE session holds only map $00 as an authored world
status: resolved
symptom: A script load to any map but $00 (every interior, cave, town and map 01) put the session offstage, a dark frame naming the guest map and room, until a load returned to map $00.
tags: love,world,maps,room-load,S004,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S004, S017
---

## Reproduction

`love/app/room_load_selftest.lua` `topple_round_trip`: from 00(8,7), `script_0271` runs its
`sLOAD_ROOM 14,$01,14,12` and must put the player on authored ground in 0E(0,1) at source (120,112),
and `script_0291` must return to 00(8,7) at (72,32). Before the fix the first load went offstage; with
the map-$0E terrain removed the test still fails ("map $0e must be installed in every app-level owner").

## Cause

Map identity stopped at the session's location. `love/world/terrain.lua` refused any map but `$00`, and
the ROM decoders (`map00_room_scripts`, `map00_art`, `map00_collision`) read only map $00's room table at
bank $05 and its 16x16 grid. Props, saves and room-record keys also assumed map $00.

## Fix

- Guest maps: `love/assets/map_header.lua` decodes the `loadMap` `00:26DC` header and room tables.
  `map_collision.lua`, `map_art.lua` and `room_scripts.lua` decode any map, RLE or templated, with the
  ROM's grid size.
- Authored maps: `love/world/world_maps.lua` discovers each map from its `<map>-<x>-<y>.terrain` files
  and `data/diorama/props/<map>.props`. `Terrain` holds one map.
- `love/app/world_map_install.lua` makes one map the App's world. `RoomSession:enter_map` switches
  records, and `RoomLoad` installs the target map.
- Saves (format V4) store the map.
- Offstage now means only a map with no terrain files.
- Map $0E (Topple) is authored from AoM M0002 rooms (0,0), (1,0), (0,1) and (1,1); see
  `data/diorama/terrain/README.md`.

Adding a map is data only. Run the `tools/aom_world_import.py` cache, register it in
`tools/aom_world_cache.py`, then draft its rooms with `tools/room_draft.py --map`.

## Remaining

- `native-actors.txt` is still a map-$00 fixture.
- The C++ `NativeAuthoredWorld` builds map $00 only.
- Other maps need an AoM registration and drafts. Topple's interiors 02(0,0) 02(0,1) 03(0,0)
  03(0,1) 04(0,1) are drafted; the registration now maps each FFA room to an AoM room, and the
  shared interior maps follow the location the story reaches first (Topple). The other locations that
  load $02/$03/$04 rooms have no AoM comparison.
