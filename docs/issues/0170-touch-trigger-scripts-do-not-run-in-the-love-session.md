---
id: 170
title: Touch-trigger scripts (SCRIPT_AT_POS) do not run in the LÖVE session
status: resolved
symptom: Walking onto a door or trigger metatile does nothing; Topple's door from 00(8,7) and its exit from 0E(0,1) run only when love/app/room_load_selftest.lua starts their scripts directly.
tags: love,room,scripts,touch,maps,S004,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S004, S017
---

## Guest behaviour

Read from the disassembly:

- `moveObject` `00:0961` probes after every move of every object. `00:09C5` returns unless the new
  OAM `x` and `y` are both multiples of 8; `00:09C1` skips one probe when bit 6 of the record's
  first byte is set. The direction comes from the moved deltas: `y` decides when it changed
  (`$04` up, `$08` down, read from the byte at `00:09EE-0A08`), else `x` (`$02` left, `$01` right),
  and no move probes nothing. `00:0A1E` skips the probe while `wMainGameStateFlags` bit 1 (a script)
  is set; otherwise `call_00_1815` runs.
- `call_00_1815` `00:1815`: `D = (y >> 3) - 1` (the object's lower 8px row), `E = (x >> 3) - 1`
  (its left column), then `tileScriptOrSpikeDamage` with `B` = direction:
  right: `E` even probes `E-1` with `$81`, odd probes `E+1` with `$01`; left: `E` even probes `E+2`
  with `$82`, odd probes `E` with `$02`; up only at odd `D`: `(E+1, D)` `$04`, `(E+1, D+1)` `$84`
  when `E` is odd, then `(E, D)` `$04`, `(E, D+1)` `$84`; down only at even `D`: the same with
  `D-1` and `$08`/`$88`. Bit 7 marks the metatile being left.
- `tileScriptOrSpikeDamage` `00:1700`: `getRoomMetaTileAttributes` `00:16AF` clamps the tile into
  the 20x16 grid (past it: last tile, or 0 when bit 7 is set) and reads the live metatile's word.
  Bit 15 set: return when `wMainGameStateFlags` bit 1 is set, else build `(Y<<4)|X` from the
  unclamped tile halves, scan the room's list at script table +2 (`call_00_2617` `00:2617`) for
  `(pos, SCRIPT_IDX)` triples until `$FF`, and call `runScriptByIndex` with `A = B`, `C` = the
  object's collision flags. The first start sets bit 1, so later probes of the move return.
  Bit 15 clear: spike damage (issue 0172).
- Scripts test `sIF_TRIGGERED_ON_BY $c9`: `$c9` is the player's flags (`setPlayerNormalSprite`
  `01:5114`, `clearPlayerDamaged` `00:0267`), and bit 7 of `A` selects ON (clear) or OFF (set).

An object standing on a script tile crosses no edge and probes nothing; stepping off runs the script
with bit 7 set; stepping back on runs it again.

Oracle (`build/ffa --autopilot --goto-script --goto 00:8,7 --save-state`, then `--press right@10:32
--press up@50:24 --press down@300:8 --press down@600:8 --press up@700:8` with `--trace '00:$0a22'
--trace '00:$173f' --trace '00:$24f0'`), logs in `scratch/room-triggers/oracle_round_trip.log`:

| move | `00:173F` registers |
| --- | --- |
| up onto 00(8,7) (72,32) | HL=`$0271` A=`$04` C=`$C9` D=`$14` |
| down onto 0E(0,1) (120,120) | HL=`$0291` A=`$08` C=`$C9` D=`$77` |
| standing on 00(8,7) (72,32) after the return | no hit |
| down off the door to (72,40) | HL=`$0271` A=`$88` |
| up back onto the door | HL=`$0271` A=`$04` |

## Cause

Two owners were missing and one value was wrong:

- `love/assets/room_scripts.lua:Scripts.decode` read only SCRIPT_IDX, not the list at +2.
- Nothing ported `moveObject`'s probe or `tileScriptOrSpikeDamage`'s script half.
- `love/game/player_form.lua` gave the normal player collision flags `$90`, so even a ported probe
  would have handed the door scripts a trigger their `$c9` test rejects.

## Resolution

- `love/assets/room_scripts.lua` decodes each room's `touch_scripts` (position, script index, story
  from the script's first byte; `$FFFF` marks an unused entry, 3 in map `$0E` room (6,1)).
- `love/game/room_metatile_attributes.lua` owns `00:16AF` (the clamp and the live attribute word);
  the NPC preflight and the attack-object tile probe now use its clamp instead of their own.
- `love/game/room_touch_trigger.lua` owns the probe (`Touch.direction`, `Touch.probes`) and the
  lookup (`Touch.position_byte`, `Touch.find`).
- `love/app/room_touch.lua` runs it after the player's move in `App:update`, from the source pixels
  `Terrain:source_pixel_position` gives before and after the step, skips a step across a room edge,
  and starts the story through `App:start_room_story` with `{ player_facing = B, collision_flags }`.
- `PlayerForm` normal flags are `$C9`.

Proof:

- `love/game/room_touch_trigger_selftest.lua`: the 8px gate, the direction bytes (including the
  literal byte reading), every probe shape above, `(Y<<4)|X`, ON and OFF lookups.
- `love/app/room_touch_selftest.lua`: through `App:update` with held keys, the player walks 45
  half-cell steps from the spawn to (72,40) in 00(8,7) around the door, steps up, and `script_0271`
  starts with A=`$04` C=`$C9`, loads 0E(0,1) and `$EC` spawns its NPC; one step down starts
  `script_0291` with A=`$08`, which returns to 00(8,7) at (72,32) and runs `script_0485`'s story.
  Standing there 120 ticks starts nothing; stepping down starts `script_0271` with A=`$88` and stays
  on map `$00`; stepping back up starts it with A=`$04`. The same sequence as the oracle table.
  Without the probe the walk never leaves map `$00`; with the old `$90` flags the trigger check fails.

## Remaining

- Only the player probes. NPC, follower and pushable moves (`03:4383`, `00:2D16`, `01:5D53`) do not.
- Spike damage, the other half of `00:1700`, is issue 0172.
- Bit 6 of the object's first byte (`00:09C1`, skip one probe) has no player owner.
- Door statuses of templated rooms (`00:07E0`) are issue 0171; the Topple route does not need them.
