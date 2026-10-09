---
id: 169
title: Room scripts stop at $EC RunRoomScript after a room load
status: open
symptom: 85 real script programs stop at $EC scriptOpCodeRunRoomScript, most of them right after an sLOAD_ROOM, so the loaded room's entry script (its spawns and story) never runs.
tags: love,room,story,scripts,room-load,S007,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S007, S017
---

## Guest behaviour

`$F3`/`$F4` load a room without running its entry script (issue 0156). `$EC`
`scriptOpCodeRunRoomScript` `00:0E73` calls `runRoomScript` `00:24D4`, which reads the current room's
script table entry and starts it with `runSubScriptFromScriptByIndex` `00:3213`, trigger `C = $C9`
and the player direction. The entry script then runs as a sub-script of the loading script, from its
first byte: setup prefix (spawns) and story. In banks `$0D`/`$0E`, 77 `sLOAD_ROOM` lines have an
`sRUN_ROOM_SCRIPT` within the next two lines; the location returns (`script_0004`, `script_0008`,
`script_000c`) end with `sCLEAR_ROOM_HISTORY` (`$AB`, 22 stops) and then `$EC`.

## Measured

`tools/check_room_script_opcodes.py` (2026-10-09): 85 of the 289 stopped programs stop at `$EC`; with map $0E authored the corpus has 292 stopped programs. The
map-$00 load in `script_03d6` is not followed by `$EC`. Topple's door scripts `script_0271` (00(8,7)
to 0E(0,1)) and `script_0291` (back) run in the LÖVE product through their `$F4` and stop at `$EC`
after 92 and 90 frames (`love/app/room_load_selftest.lua`), so 0E(0,1) is entered without its
setup or story.

## Plan

`$EC` is the entry half of `RoomSession:activate` run as a nested call: evaluate the current area's
setup prefix through `room_setup_runtime` for its roster, install the spawns through
`love/app/room_area.lua`, and push the entry story's program set as a call frame of the running
runner, which today holds one program set. Offstage it has no room record and must refuse by name.
