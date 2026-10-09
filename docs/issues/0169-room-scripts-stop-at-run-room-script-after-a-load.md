---
id: 169
title: Room scripts stop at $EC RunRoomScript after a room load
status: resolved
symptom: 85 real script programs stop at $EC scriptOpCodeRunRoomScript, most of them right after an sLOAD_ROOM, so the loaded room's entry script (its spawns and story) never runs.
tags: love,room,story,scripts,room-load,S007,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S007, S017
---

## Guest behaviour

`$F3`/`$F4` load a room without running its entry script (issue 0156). In banks `$0D`/`$0E`, 77
`sLOAD_ROOM` lines have an `sRUN_ROOM_SCRIPT` within the next two lines; the location returns
(`script_0004`, `script_0008`, `script_000c`) end with `sCLEAR_ROOM_HISTORY` (`$AB`) and then `$EC`.

Read from the disassembly:

- `scriptOpCodeRunRoomScript` `00:0E73` calls `runRoomScript` `00:24D4`, which reads the entry index
  N (not N+1 or N+2) from `wRoomScriptTable`, the table `loadMap` `00:26DC` points at the loaded room.
- It starts N with `runSubScriptFromScriptByIndex` `00:3213`: the current script pointer is pushed as
  a stack frame of kind 2 (the `sCALL` kind, `jumpToScriptAtAddressDE` `00:3304`), so the entry
  script nests and `scriptOpCodeEND` `00:3297` returns to the byte after `$EC`.
- `00:3213` enters at `runScriptFromScriptByIndex` `00:31C7`, past `runScriptByIndex` `00:31AD`'s
  `wMainGameStateFlags` bit 1 drop and its stores of `wScriptPlayerFacingDirection`,
  `setDirectionScriptFlags` and `wScriptTriggerCollisionFlags`. The `A` and `C = $C9` that
  `runRoomScript` loads are overwritten or unread: the entry script keeps the caller's trigger, and it
  is never dropped for a running script (it is the running script).
- The entry script runs from its first byte, so its setup prefix spawns as script opcodes, then its
  story half continues at the pc the prefix leaves at (issue 0167).
- Nothing re-enters the cleared history or primes the census; the load did both.

Oracle (`build/ffa --autopilot --goto-script --goto 00:8,7`, then walking onto the door with
`--trace '00:$24f0'`): `runRoomScript` hands `runSubScriptFromScriptByIndex` HL=`$00FB` after
`script_0271`'s load of 0E(0,1), and HL=`$0485` after `script_0291`'s load of 00(8,7).

## Cause

`love/assets/room_story_program.lua` had no `$EC` row, so `love/game/room_story_runner.lua` stopped
every program at it, and no owner could populate a loaded room from its entry script.

## Resolution

- `love/assets/room_story_program.lua` decodes `$EC` as `run_room_script` (handler `$0E73`).
- `love/game/room_story_runner.lua` `TRANSITIONS.run_room_script` asks the effect owner, indexes the
  returned story's programs into the runner's own table (`Runner:_add_programs`; a record's decoded
  set is never written) and pushes the story as a call frame. The trigger is the runner's, so it is
  inherited.
- `love/app/room_session.lua` `RoomSession:populate` is the one entry-script evaluation: walking in
  (`activate`) and `$EC` (`run_room_script`) both use it. `run_room_script` keeps the history and the
  census as the load left them, restores the RNG on a refusal, refuses offstage by name, and refuses
  an area with live NPCs (the guest's spawns would join them; not ported).
- `love/app/room_story_bootstrap.lua` installs the populated area through `love/app/room_area.lua`
  and rebinds the running story's area owners, as a load does.

Proof:

- `love/game/room_story_runner_selftest.lua` `run_room_script`: the story runs as depth 2, keeps the
  caller's `$c9` trigger (and skips under `$81`), returns to the byte after `$EC`, continues when no
  story is handed over, fails by name on a refusal, and leaves the caller's decoded set unwritten.
- `love/app/room_load_selftest.lua` `topple_round_trip`: `script_0271` loads 0E(0,1) and `$EC`
  spawns its one NPC from table 43 with the history head unchanged; `script_0291` with
  `wScriptFlags0C.0` set loads 00(8,7) and `$EC` runs `script_0485`'s story from 0e:5b4f, whose
  `sCALL script_0475` spawns from table 80. A second `$EC` into the populated area and an offstage
  `$EC` refuse by name. Against the previous HEAD both scripts stopped at `$EC`.
- `tools/check_room_script_opcodes.py`: 190/256 opcodes (was 189), 57 reached (56), 6051
  instructions (5881) in 1511 programs, 207 programs stop across 26 opcodes (292 across 27); none at
  `$EC` (85).

## Remaining

- `$EC` into an area with live NPCs refuses. The guest appends to the NPC slots; the port's
  roster numbers object ids from 7 and would need the lifecycle's append path.
- `$ED` RunRoomExitScript `00:0E77` and `$EE` RunRoomAllKilledScript `00:0E7B` are the same routine
  for N+1 and N+2 and stay unported (no real program reaches them).
- `setDirectionScriptFlags` `00:3C24` (flags 3-6 from the trigger direction) is not ported; the
  room-entry trigger still passes the facing index, which only the `< $80` test reads.
