---
id: 167
title: Room setup gating starts a story the guest skips
status: resolved
symptom: At New Game, entering map-$00 room (7,3) runs the tower-sinking story (script_03e8 from 0e:4fb6, 165 sSET_ROOM_TILE writes), which the guest does not run until flag 04.2 is set.
tags: love,room,story,scripts,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S017
---

## Reproduction

`luajit scratch/actor-world/flag_probe.lua` runs a New Game session and evaluates room (7,3)'s
setup program. Flag 34 (`wScriptFlags04.2`) is clear. The setup returns `unsupported` with the
story source at `$038fb6` (0e:4fb6).

## Cause

`love/game/room_setup_runtime.lua:evaluate` treats a jump to any pc at or past `unsupported.at` as
reaching the unsupported story. script_03e8 opens with `sIF_FLAG wScriptFlags04.2` (0e:4fae). With
the flag clear, the guest jumps to 0e:50ad (`sIF_FLAG wScriptFlags0B.5; sCALL script_0475; sEND`),
past the whole tower sinking. `evaluate` dropped the pc it had reached, and the room record held
only one static `story_source`, the prefix boundary 0e:4fb6. App started that story whenever the
record had one.

## Guest evidence

The embedded SameBoy oracle ran the `--autopilot` opening, then warped to (8,3) with
`--goto-script --goto 00:8,3` and saved a state. Walked left into (7,3) with
`--trace '00:$3727'` (getNextScriptInstruction), it fetches script bytes at
0e:4fae (`sIF_FLAG wScriptFlags04.2`), then 0e:50ad (`sIF_FLAG wScriptFlags0B.5`), then 0e:50b4
(`sEND`). The tower sinking at 0e:4fb6 never runs.

The cause was not specific to (7,3). Every one of the 21 map-$00 entry scripts with a story is a
flag-gated block, so the static start at the boundary ran the gated block whatever the flags. At New
Game 19 of the 21 rooms started at the wrong pc. (7,3) ran the tower sinking, 17 rooms ran
`sCALL script_0475` (an NPC spawn) and (4,3) ran `sCALL script_04af`. In the guest those gate flags are
clear, so the prefix jumps past the call to a lone `sEND` or a trailing check.

## Resolution

The entry script is one program from its first byte, and the hand-off between its two halves is
now exact:

- `RoomSetupProgram.story_entries` lists every pc at or past the prefix boundary that the prefix's
  control flow can reach: the fall-through boundary and each branch target beyond it.
- `love/assets/map00_room_scripts.lua` decodes the story program set rooted at all of them
  (`story_entries`, replacing `story_source`).
- `room_setup_runtime.lua:evaluate` returns the pc it actually reached as `story_entry`.
- `Scripts.entry_story` picks that entry. A lone `sEND` runs nothing, the same rule
  `Scripts.runs_story` applies to the exit and defeated scripts.
- `RoomSession:activate` stores it as `current.entry_story` and App starts it. App no longer starts
  a story the setup did not reach.

Proof:

- `love/game/room_setup_handoff_selftest.lua` takes all 21 story rooms through every assignment of
  the flags their prefix tests (46 assignments, 43 entries, every entry reachable). It runs each
  script once through the shipping setup runtime and once from its first byte through the story
  runner, and requires the same pc. Against HEAD's hand-off (always the boundary) it fails at
  (7,0): hands $39b95 where the script reaches $39b98. 24 of the 46 assignments differed.
- `love/app/room_story_activation_selftest.lua` activates the three story areas with authored floor
  through the App under each reachable entry. Five entries start, and two (lone `sEND`) run nothing.
  (7,3) at New Game starts at 0e:50ad and writes no room tiles. With flag 04.2 set it starts the
  tower sinking at 0e:4fb6 and makes 390 `sSET_ROOM_TILE` writes, counting loop and call repeats.
- `love/app/authored_reach_selftest.lua` sets `wScriptFlags0C.0`, without which (8,7)'s prefix
  reaches a lone `sEND`. The story then starts at 0e:5b4f. `quest_area_selftest` needed no flag:
  its (7,3) exit scenario never depended on the tower sinking.

The opcode measurement now walks the extra entry roots: 4914 instructions in 1492 programs, up from
4875 in 1470. Coverage is still 186/256, with 511 programs stopping across 27 opcodes.
