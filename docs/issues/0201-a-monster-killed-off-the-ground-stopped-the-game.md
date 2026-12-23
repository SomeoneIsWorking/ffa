---
id: 201
title: A monster killed where nothing walks stopped the game
status: resolved
symptom: The game stopped with "death-chest nearest tile has no authored floor in its room" when a blow knocked a monster over a cliff's edge or a tree and killed it, if it had a chest to leave.
tags: love,npc,chests,S007
created: 2026-12-23
updated: 2026-12-23
state-items: S007
---

## Cause

The chest lies on the 8 px tile nearest the monster. `love/game/death_chest_position.lua` demanded a floor there. FFA asks for none. The
scripted player (`tools/play_story.lua`) met it in 00(7,5).

## Fix

The chest keeps the monster's own height there, and stays inside the room's picture. `love/game/death_chest_selftest.lua` covers both.
