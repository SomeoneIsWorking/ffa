---
id: 199
title: Monsters walked out of their room by its lower edge
status: resolved
symptom: In 00(13,10) a monster walked south through solid ground to 00(13,13); the room never counted as cleared and its chest never came.
tags: love,npc,collision,S010
created: 2026-12-23
updated: 2026-12-23
state-items: S010
---

## Cause

FFA's objects may stand on the lower edge of their room, y = 128. Here the rooms join, and that line is also y = 0 of the next room. The
monster's place was read as the next room's, where nothing stops it. `tools/play_story.lua` found it.

## Fix

`love/game/playfield.lua` `source_of` and `room_of` give the line between two rooms to the upper one, for every object but the player. NPC
movement, slides, pushed objects, talking, death chests and Ice's snowman use them. A chest from a monster that dies on the edge stands
half a tile inside. `love/game/npc_actor_runtime_selftest.lua` covers it.
