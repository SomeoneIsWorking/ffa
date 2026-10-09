---
id: 156
title: The poison-gas area stops at an off-world room load
status: resolved
symptom: Entering map-$00 area (3,8) steps the player in, fades to black and fails at `$F3` LoadRoomInstant at $38f47, so the player is never sent back or poisoned.
tags: love,room,story,scripts,S007,S017
created: 2026-10-08
updated: 2026-10-09
state-items: S007, S017
---

## Reachability

Area (3,8) is authored (issue 0161) but, as in AoM, the New Game spawn does not walk to it: its
region joins the start region only through other maps or warps, which are not built yet.
`love/app/authored_reach_selftest.lua` pins that separation, and
`love/app/room_story_activation_selftest.lua` activates the area directly, which starts this
story. Ticked, the story takes the two steps and the fade, then refuses with "room story flag
branch target is unavailable": the `wScriptFlags0D.7` test at `$38f40` continues at `$38f47` on
both paths, and that is the `$F3` the program decoder stops before.

## Guest behaviour

Entry script `script_03d6` (`0e:4f39`), gated on `!wScriptFlags05.0`:

1. two `$80` player steps forward, `$BD` fade to black, optional `sCALL script_0470` on `wScriptFlags0D.7`;
2. `$F3` load map `$0F` room `$55` at tile (20,0), `$BC` fade to normal, message "AAARGH!! Poison gas!!";
3. `$BD` fade to black, `$F3` load map `$00` room `$28` at tile (11,6), `$BC` fade to normal;
4. `$C4` give status 1 (poison).

`$F3` is `scriptOpCodeLoadRoomInstant` `00:11CE` → bank01 `loadMapInstantSequence` `01:414C`:
operands are map, room byte (`(roomX << 4) | roomY`), tile x, tile y; `showPlayerAtTile` `01:44A5`
places the player at `x = tile_x * 8 + 8`, `y = tile_y * 8 + 16`; `loadMapInstantFinalSetup`
`01:43EE` removes NPC objects and destroys the player attack.

## Plan

- `$F3` with a map-`$00` target relocates the player to that area and tile in the connected world and
  activates the area there; this is the "sent back" leg.
- A load whose map has no authored LÖVE world (here `$0F`, the gas backdrop) does not move the player:
  the session goes offstage — the screen stays dark through `$BC` — until a load returns to map `$00`.
  This is a comparison-baseline delta: the original shows map `$0F` room `$55` behind the message.
- `$BC` FadeToNormal is ported as the inverse of the existing fade owner.

## Resolution (2026-10-09)

Cause: `love/assets/room_story_program.lua` had no `$F3`/`$F4`/`$BC` rows, so the decoder ended
`script_03d6` at `$38f47` and the runner refused the branch that lands there.

Guest facts, read from the disassembly and checked on the oracle (`build/ffa --autopilot --trace`, the
opening's `sLOAD_ROOM 1, $47, 18, 10`):

- Operands: `00:11B7`/`00:11CE` read B = map, C = room. `drawRoomFromMap` `01:4387` calls `loadMap` with
  A = map, E = room >> 4 (x), D = room & `$0F` (y): traced A=`$01`, E=4, D=7. The final setup reads
  tile x then tile y into B, C, and `showPlayerAtTile` `01:44A5` passes E = tx*8+8, D = ty*8+16 (8-bit)
  to `updatePlayerPostion`: traced B=18, C=10, E=152, D=96. The facing is kept
  (`getPlayerDirection & $0F`, then `| $10`).
- Each handler calls a bank01 jump table once per frame, indexed by `wScriptOpCounter`, and fetches
  the instruction after its four operands when `LoadMapEnd` `01:448C` clears the counter. The script
  continues in the new room. `drawRoomFromMap` and the final setup each advance HL by two
  (`01:43A0`, `01:441F`/`01:43EB`). The gameStateScript loop stores HL back as the script pointer
  (`00:3274`).
- `$F3` `loadMapInstantSequence` `01:414C`: count, VRAM wait, draw, VRAM wait, final setup, end.
  It has no screen effect; scripts wrap it in `$BD`/`$BC`.
- `$F4` `loadMapWithShutterEffectSequence` `01:4130` adds the shutter: `prepareShutterEffect`
  `01:419C` (SFX `$24`, close scanlines `$00`/`$7C`), close `01:41D6` (+2/-2 per call, 31 calls), the
  final setup loads the open scanlines `$3C`/`$40` and plays SFX `$23` (`01:43CC`-`01:43E2`), and open
  `01:4205` counts the 30 close steps back down. When `wPlayerSpecialFlags` bit 1 (Dark) is set, it uses
  the dark scanline tables. The oracle's opening `$F4` took 79 calls: prepare 1, VRAM 6, close 31,
  draw 1, VRAM 8, final setup 1, open 30, end 1.
- Room state: `loadMap` `00:26DC` runs `loadRoomMetaTilesRLE` `00:242B` on both encodings, so the
  cleared history and flag 7 update as on a walk-in. `drawRoom` `01:474E` primes the enemy census
  while the old NPCs still exist. The final setup's `removeNpcObjects` `00:0375` keeps only classes
  `$C0`/`$D0`/`$40`/`$50`. It puts a follower (`$D0`) on the player's tile when no object is moving,
  and runs `playerAttackDestroy`. `LoadMapEnd` restores collision `$C9` in the normal form.
- **No entry script runs.** Neither sequence calls `runRoomScriptOnRoomEnter` `00:2460`. `$EC`
  `scriptOpCodeRunRoomScript` `00:0E73` runs it as a sub-script; in banks `$0D`/`$0E`, 77
  `sLOAD_ROOM` lines have an `sRUN_ROOM_SCRIPT` within the next two lines (issue 0169). The only
  difference between `$F3` and `$F4` is the shutter, its two SFX and the dark variant.

Port:

- `love/assets/room_story_program.lua` decodes `$F3`/`$F4` (shape `room_load`: map, room byte split
  into x/y, tile x, tile y) and `$BC`. `love/game/room_story_runner.lua` parks in `waiting_room_load`
  until the load owner reports `LoadMapEnd`.
- `love/game/room_load_sequence.lua` owns the two step lists, one guest call per tick. The VRAM waits
  take their one-call minimum because the port has no copy queue, so `$F4` takes 67 calls and `$F3` 6.
- `love/game/room_story_visual_effects.lua` owns the shutter band and `$BC`, which reads the fade rows
  from `$15` down. The fade overlay is now normalised to the normal palette, so `$BD`'s first call and
  `$BC`'s last draw nothing; before, the normal palette drew 8% black.
- `love/app/room_load.lua` composes the final setup. `RoomSession:load` (`love/app/room_session.lua`)
  updates the history, primes the census with the old records, replaces the area with an empty
  lifecycle and moves the session's explicit location `{ map, room }`. The player is placed at
  `world:position_from_source(room, (tx*8+8, ty*8+16))`. `love/app/room_area.lua` installs the area's
  live owners and is shared with `App:activate_room`, so walking in and loading install an area the same
  way. The story's room-bound owners (spawns, room tiles, NPC movement, `$BA` anchor) rebind to the
  loaded room.
- A location the authored world does not hold (`Terrain:has_room`, map `$00` only) is **offstage**:
  `RoomSession:offstage()` names it, App runs no gameplay tick, `love/render/offstage.lua` draws a dark
  frame labelled "Offstage: map $0F room (5,5) has no authored world", and saving refuses. A load back
  to an authored map `$00` room or a save load restores play.

Proof:

- `love/app/room_load_selftest.lua` activates (3,8) through the App. The story goes offstage at
  0F(5,5) with history head (`$0F`, `$55`), shows the message and returns to 00(2,8) at source
  (96,64) with history head (`$00`, `$28`). It installs (2,8)'s area without its entry script and
  ends with the player poisoned and the palette normal in 448 frames. Walking out activates (2,7).
  An offstage round trip through `RoomLoad.place` runs no gameplay tick offstage and resumes after
  the return. On HEAD the same test fails: App raises "room story flag branch target is unavailable",
  and the map-$00 corpus has 1 program stopping at `$F3`; now none does.
- `love/game/room_load_sequence_selftest.lua`: 67 / 6 calls, SFX `$24` then `$23`, placement behind
  the closed shutter. `love/game/room_story_visual_effects_selftest.lua`: shutter 31 + 30 calls, `$BC`
  black to normal in 66.
- `tools/check_room_script_opcodes.py`: 189/256 execute (was 186). 289 programs stop (was 511), and none
  stops at `$F4` (was 328), `$F3` (was 9) or `$BC` (was 4). `$EC` is now the largest wall at 85.

Not ported or deviating:

- The original shows map `$0F` room (5,5) behind the message; the port shows the offstage frame
  (a comparison-baseline delta).
- The VRAM waits take one call each; the guest's depend on its copy queue (6 and 8 on the opening load).
- The Dark shutter tables and the follower placement have no LÖVE owner (no `$D0` follower exists).
- An offstage room has no decoded scripts, so its all-enemies-defeated story cannot run. The census
  still marks its history entry cleared, as the guest does when the old room had living enemies.
- `$80` and other player operations offstage act on the last map-$00 position.
