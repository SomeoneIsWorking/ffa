---
id: 157
title: Every authored room with an entry story fails activation in the shipping App
status: resolved
symptom: Entering map-$00 room (7,3) fails `App:activate_room` with "room story spawns require tables, lifecycle, collision, room, player, world, RNG, and callbacks", so `App:update` asserts and the story never starts.
tags: love,room,story,scripts,S017
created: 2026-10-08
updated: 2026-10-08
state-items: S017
---

## Reproduction

`luajit scratch/special-effect/drive_room73.lua <repo>` runs New Game, places the player on room
(7,3)'s authored floor and calls `App:activate_room(true)`. The call returns `ok = false` with the
message above.

## Cause

`love/app/room_story_bootstrap.lua:Bootstrap.start` passes `app.room_session.spawns` to
`RoomStorySpawns.new`. That value is the decoded table from `love/assets/npc_spawn.lua`
(`Spawns.decode`), with no `activate` and no `active_table`. `RoomStorySpawns.new` requires the
stateful `love/game/room_npc_spawns.lua` (`RoomSpawns`) and refuses anything else. Every
`room_story_*` selftest uses fakes, so nothing composes the real pair.

## Evidence that the rest of the story path works

If the scratch driver wraps only this argument as `RoomSpawns.new(spawns, random)`, room (7,3)'s whole
entry story runs through `App:update` to `completed` in 1190 ticks. That includes the four `$BA`
special effects.

## Proper fix

Decide which owner holds the room's live `RoomSpawns`. The guest has one spawn-table selection per
room, so it should be the instance room activation already uses, not a second one built in the
bootstrap. Then pass that instance, and add an App-level selftest that activates a real story room.

## Resolution

`love/game/room_npc_roster.lua:RoomRoster.from_room` now returns the live `RoomSpawns` its context
activated; `RoomSession:activate` keeps it as `current.spawns`, and the bootstrap hands that one instance
to `RoomStorySpawns`. A story's `$FC`/`$FD` therefore act on the same spawn selection the room setup
made, as the guest's single `wNpcSpawnTypes` does. `love/app/room_story_activation_selftest.lua`
activates every map-$00 story area that has authored floor through the real App: before the fix it
fails at (7,3) with the message above, after it both such areas — (7,3) and (8,7) — start their stories.
The other 19 story areas have no authored terrain yet, so the product cannot reach them (S015).
