---
id: 144
title: LÖVE room scripts stop at setup prefixes
status: investigating
symptom: Room entry only executes NPC setup; source story opcodes such as sSET_MUSIC and sMSG remain an explicit unsupported boundary, so natural room dialogue cannot begin.
tags: love,room,story,scripts,S017
created: 2026-09-12
updated: 2026-09-12
state-items: S017
---

## Root cause

`love/assets/room_setup_program.lua` owns the bounded `sIF_FLAGS`, flag-write, and NPC setup prefix
needed for roster construction. The entry-script corpus also uses the same `$FC`/`$FD` NPC table and
column operations inside room-entry story paths; accepting their bytes without applying their table
selection, source placement, object allocation, and live-runtime effects would leave the story state
divergent. Room entry is therefore not a message-only extension: source trigger discovery and the
nested script/control-flow lifecycle must be ported together.

The map-$00 table itself does not store three separate words per room. Its one source script index
is a contiguous family: entry is `N`, exit is `N+1`, and all-enemies-defeated is `N+2`, matching
bank00 `$2460-$24c6`. `love/assets/map00_room_scripts.lua` now retains all three indices and source
pointers; only entry setup is evaluated today.

## What was tried / dead ends

Decoding only `sSET_MUSIC` would make two room requests observable but would not execute source
calls, motion, or any reachable `sMSG` path. The implementation therefore keeps setup ownership
separate from a story decoder and runner, with each unsupported operation remaining explicit.

## Resolution
The bounded story suffix is now decoded by `love/assets/room_story_program.lua`. It follows source
`sCALL` targets into a source-keyed program set and retains `sMSG`, trigger, flag, music, SFX, and
delay operands, stopping with an explicit unsupported boundary rather than treating unknown bytes
as terminators. `love/assets/map00_room_scripts.lua` exposes that decoded set alongside the setup
prefix. The decoder remains source data only; runtime execution is now composed separately below,
with unsupported operations still open.
`love/game/room_story_runner.lua` and `love/game/room_story_session.lua` now execute the supported
suffix operations on room activation, including source trigger predicates, calls, flag/music effects,
delays, and message acknowledgement. The session blocks gameplay while active; unsupported source
operations fail explicitly. The real map-$00 corpus contains 21 story roots and 40 recursively
discovered call programs; `sPLAYER_CURE_STATUS` (`$c2`) and the source `$FC`/`$FD` NPC table/spawn
operations are now handled through their shared status and room lifecycle owners. The remaining
unsupported boundaries are `$b0` room-tile mutation, `$80` player step, and `$a0` chocobo form.
Room music is currently recorded as a semantic request, not played.
