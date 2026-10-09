---
id: 171
title: Door statuses of templated rooms are not ported
status: resolved
symptom: In a templated map (wMapEncodingType != 0) the LÖVE session never consulted the room's door bytes or wDoorStates, so a move into an interior's door ran nothing and the player could not leave Topple's houses.
tags: love,room,scripts,doors,maps
created: 2026-10-09
updated: 2026-10-09
state-items: S007, S017
---

## Reproduction

Walk into Topple's inn (script_02a8 at 0E(0,1) cell (7,2) loads 04(0,1) with the player at
source (80,112)) and press down. The guest runs the inn's south door byte and returns to 0E(0,1) at
(120,56); the LÖVE session refused the move into the wall and stayed in the inn.

Oracle (`build/ffa --headless --load-state scratch/route-maps/oracle/in_inn.state --press down@10:8
--trace '01:$51bb' --trace '00:$24f0' --frames 400 --dump-state`, log
`scratch/route-maps/oracle/inn_exit.log`): the first down request reaches `runScriptAndStopKnockback`
`01:51BB` with B = 4 (the door byte) and C = `$08`, and the frame ends on map `$0E` room (0,1) with
the player at (120,56) facing south.

## Guest behaviour

- `processPhysicsForObject` probes the tile ahead of a move request (`00:0709-07DF`), before the
  object moves. `checkObjectTileCollisions` `00:18C0` steps one row down and ANDs the tile's
  attribute word with its right neighbour's.
- `checkTileCollision`'s land branch (`00:1983-1A0A`, collision mode 1): a door-dependent word
  (land bits `$30` clear) calls `getDoorStatus` `00:23B9`, which returns at once on an RLE map and
  otherwise asks `checkMovingInPossibleDoorLocation` `00:2385` for the slot (`doorMetatileLocation`
  `00:221D`, slots S N W E, bit 7 for the second metatile). B is the door byte unless wDoorStates
  holds C's bits, then 0. Passage then needs bit `$08` of the neighbouring word (`$19bc`).
- `.blocked` `00:07E0`: B ≠ 0 runs the script through `runScriptAndStopKnockback` with A = C & `$7F`
  and C = `$C9`; `00:081D` treats B in 1..16 as blocked too, so a door byte up to 16 always runs.
  `00:07EF` skips it while a script runs.
- `loadRoomMetaTilesTemplated` `00:256F` fills wDoorStates: doors with bit 7 and the door entered
  through start open; a script load passes A = 0. The four door bytes follow the template entry in
  the order east, west, north, south.

## Cause

Nothing ported the land door branch: `love/assets/map_collision.lua` read the door bytes only to
skip them, no session owner held wDoorStates, and `App:update` ran only the after-move touch probe
(issue 0170).

The walk also hit two story faults on the way out: the location-return scripts (script_0004/0008/000c)
stopped at the unported `$AB` sCLEAR_ROOM_HISTORY, and `$C5` wrote the wrong flag byte (issue 0174).

## Resolution

- `love/assets/map_header.lua:MapHeader.door_bytes` reads a templated room's four door bytes (one
  reader; `map_collision.lua` uses it), and `love/assets/room_scripts.lua` decodes each byte's story.
- `love/game/room_door.lua` ports the slots, getDoorStatus, the land door branch, `call_00_1a0b`,
  `$19bc` and `.blocked`'s choice (`Door.script`), plus wDoorStates' initial value
  (`Door.initial_states`, `Door.entered_through`).
- `RoomSession:install_room` sets `{ bytes, stories, states }` when an authored templated room
  becomes current (walk-in or script load), nil on an RLE map.
- `love/app/room_door.lua:RoomDoor.before_move` runs before the player's move in `App:update`; a hit
  turns the player (`Simulation:face`), drops the move and starts the door's story with
  `{ player_facing = direction, collision_flags = $C9 }`.
- `$AB` sCLEAR_ROOM_HISTORY (handler `00:0D83`) clears the four-area cleared history
  (`History:clear`).

## Tests

- `love/game/room_door_selftest.lua`: the inn's south door runs byte 4 with A = `$08` from (80,112),
  and the misaligned, short, water-mode, east, opened, blocked-high-byte and open-high-byte cases,
  the slot table and the initial states.
- `love/app/topple_interiors_selftest.lua`: through `App:update` with held keys, from Topple's arrival
  the player walks to each of the five house doors, enters (touch script, `$C5` location, arrival at
  the interior's (80,112), doors installed), presses down once (no move, facing south, door byte with
  A = `$08`, C = `$C9`) and lands back at the house door. Fails before the fix at "the first move
  request into the south door must run its script".

## Door states across a save, and the door opcodes

The guest's save holds no wDoorStates. jp_02_71fb writes `$d7a7`, `$d6bf`, `$d69b` and the 8-byte
resume record (getGraphicsAndMusicState `02:7735`: map, room, tile E/D from
getObjectNearestTilePosition `00:05EF`, form, music, the two metatiles under the player). On load,
loadSRAMCreateInitScript `02:7A7F` builds script `$0b`: `$F4` (loadMap with A = 0, so only bit-7
doors start open), two `$B0` writes of the saved metatiles, and loadSRAMInitScriptOpenDoorIfInDoorway
`02:7ABF`, which adds `$E0`/`$E2`/`$E4`/`$E6` when (E, D) is in its table at `02:7AED`. A door opened
anywhere else is closed again after a load.

`$E0`-`$E7` (handlers `00:0F88`-`00:0FD5`) call openDoor `00:235B` and closeDoor `00:22FE` with a
fixed direction: set or clear the wDoorStates bit, draw door picture 0 (open) or the door byte's own
picture (closed), and on close push the player standing in the doorway back with call_00_22bb
(x < `$18` → `$18`, x ≥ `$89` → `$88`, y < `$18` → `$18`, y ≥ `$71` → `$70`). Neither does anything
on an RLE map.

Door scripts choose their door by script flags 1-4, which setDirectionScriptFlags `00:3C24` sets from
runScriptByIndex's A (east, west, north, south); the runner did not set them, so script_0001 opened no
door.

- `love/assets/map_collision.lua` keeps a templated map's template, door pictures and room layouts;
  `Collision.install_tiles` draws a room for the door it is entered through.
- `RoomSession:install_room` redraws the entered room from the ROM (A = 0 on New Game and save
  loads) and installs wDoorStates; `RoomSession:set_door` is openDoor/closeDoor's state and picture.
- `love/app/room_door.lua`: `RoomDoor.execute` (the opcodes, with the close push) and
  `RoomDoor.restore_doorway` (`App:restore_save`).
- `Door.doorway`, `Door.close_push` and `Door.nearest_tile` in `love/game/room_door.lua`.
- `Runner:start` sets the direction flags (`Progression:set_direction_flags`).

`love/app/room_door_selftest.lua`: script_0001 with A = south opens the inn's south door (state bit
and picture 0), the player walks into the doorway (y = 120, D = 13), a save there loads with the door
open, closing it pushes the player to y = `$70`, and a save at y = `$70` loads it closed.

## Remaining

- The save omits the resume record's two metatiles and their `$B0` restore (0178).
- closeDoor's follower push (`00:234A`) refuses by name.
- Only the player probes doors; NPC, follower and pushable moves do not.
- Only the inn's return is oracle-traced; the other four returns are checked against the decoded
  location-return script, not a trace (Topple's NPC blocked the oracle route).
