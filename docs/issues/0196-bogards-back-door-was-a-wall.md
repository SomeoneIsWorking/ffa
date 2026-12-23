---
id: 196
title: The door behind Bogard's house was a wall
status: resolved
symptom: Bogard steps aside from his back door, and the player still cannot leave through it.
tags: love,doors,collision,S005,S007
created: 2026-12-23
updated: 2026-12-23
state-items: S005, S007
---

## Cause

FFA hides the door behind a tile that the story changes. The hand-drawn house had a plain wall there, so nothing opened. The scripted
player (`tools/play_story.lua`) found it.

## Fix

The house's stage file places a shutter with the tiles that mean it is shut (`shut=$12,$13`). `love/render/stage_furniture.lua` draws it
open or shut from the live tile, and `love/game/room_tile_mutation.lua` `plant_shut` opens and closes its ground with it.
