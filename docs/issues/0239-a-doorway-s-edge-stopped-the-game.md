---
id: 239
title: Walking through a doorway close to its frame stopped the game
status: fixed
symptom: In the passage from 0D(0,5) to 0D(0,6), and in every like doorway, the game ends with "player has no authored presentation surface" when the hero walks close to the frame.
tags: love,render,crash,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

Issue 0236 draws a sprite a little north of a near wall, which would hide its feet. On the first line of a room, beside the frame of its
north doorway, that place lay outside the room, where the stage has nothing to stand on. The story player never draws, so its runs did
not show it; filming one (`tools/film_story.py`, plan 0196) did, in chapter 6.

The same held for the sides: in the outer wall's column, as in a side doorway whose door is shut, the sprite was moved out of the room.

## Fix

`love/render/indoor_place.lua` keeps the sprite inside its room. `love/render/diorama_selftest.lua` asks at those lines. Asked once at every eighth of a
cell of every indoor room, no place is left without a picture.
