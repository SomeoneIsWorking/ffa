---
id: 194
title: A castle door that opened kept its ground closed
status: resolved
symptom: Pressing against a closed door in a castle or cave drew it open, and the player could not walk through; the way out of Willy's cell, 04(4,1), was shut.
tags: love,doors,collision,S007
created: 2026-12-23
updated: 2026-12-23
state-items: S007
---

## Cause

`Mutation.install_room` closes the cells of a dungeon room's closed doors, and `RoomSession:set_door` drew the open picture without
opening those cells. The next room's half of the doorway stayed closed as well: FFA opens the door a room is entered through as it
loads the room (00:256F), but here the rooms join and the player has to stand in that half first. The tests put the player into rooms by
their scripts' loads and never walked through a door that had been closed. `tools/play_story.lua` found it.

## Fix

`love/game/room_tile_mutation.lua` `set_doorway` opens and closes the ground with the picture, and `open_far_side` opens the next room's
half of any open doorway. `love/app/room_door_selftest.lua` walks out of the cell and back in.
