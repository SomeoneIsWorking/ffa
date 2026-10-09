---
id: 167
title: Room setup gating starts a story the guest skips
status: open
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
past the whole tower sinking. LÖVE then starts the story at the static `story_source` 0e:4fb6.

## Proper fix

The setup evaluation should hand the story the pc it actually reached. The story then starts there,
or ends when that pc is the trailing check. Only a pc equal to the unsupported instruction is "the
story". `love/app/quest_area_selftest.lua` runs room (7,3)'s story from a New Game session and
must set flag 04.2 first once this is fixed.
