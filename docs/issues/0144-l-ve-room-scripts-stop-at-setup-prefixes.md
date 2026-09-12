---
id: 144
title: LÖVE room scripts stop at setup prefixes
status: investigating
symptom: Room entry executes only a subset of the source story suffix; player-step, chocobo-form, fade, and screen-shake operations remain explicit boundaries, so complete natural dialogue coverage is not established.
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
pointers; entry setup and the supported room-entry story suffix are evaluated today.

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
delays, message acknowledgement, and the `$80` player step. The session blocks gameplay while active; unsupported source
operations fail explicitly. The real map-$00 corpus contains 21 story roots and 41 recursively
discovered call programs; `sPLAYER_CURE_STATUS` (`$c2`) and the source `$FC`/`$FD` NPC table/spawn
operations are now handled through their shared status and room lifecycle owners. `$B0` room-tile
mutation is decoded with its three source operands and applied through `RoomArtRuntime`'s copy-on-write
source-room view, which invalidates the static textured-ground cache while leaving the native authored
collision owner unchanged. `$80` advances the shared fixed-step simulation to the next source 8-pixel
boundary and completes blocked moves as a source action. `$a0`/`$a1` now perform Chocobo/Chocobot
conversion through the player-form owner, including the nearest-8-pixel snap, source collision
classes, combat suppression, and decoded form tile-order pages. `$bd` fade-to-black, `$bf` flash, and
`$fb` screen shake now have source-timed LÖVE presentation owners. The real corpus now retains `$ba`
special effects and `$f3` instant room loads as explicit boundaries.
Room music is currently recorded as a semantic request, not played.
