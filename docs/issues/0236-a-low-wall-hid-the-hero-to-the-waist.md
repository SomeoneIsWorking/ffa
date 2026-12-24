---
id: 236
title: Walls outdoors hid the hero who stood against them
status: fixed
symptom: Standing against a parapet or a low bank to the south, in the first arena for one, only the hero's upper half shows; against a wall in the north or beside him he may vanish.
tags: love,render,stage,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

FFA lets the hero's feet reach the line of a wall's tile and draws him whole over it. In a hand-designed stage that wall has a body, and
one of 0.45 cells already covers a quarter of a cell of ground, and half a sprite with it. Found by playing by hand
(`tools/live_play.py`).

On the line of a wall in the north the sprite lay in the wall's own face and what hung there hid it, and a wall beside him covered the
half that FFA lets stand in its tile, as indoors before `love/render/indoor_place.lua`. A boss at the top of the arena was also behind
the status bar while the hero stood at the bottom.

## Fix

`love/render/outdoor_place.lua` draws a sprite clear of the walls its feet touch, wooded ledges included, by at most half a cell; where it stands for the game
does not change. While a boss is fought `love/render/boss_camera.lua` shows the whole room, still, as FFA's screen does. Indoors `love/render/indoor_place.lua` keeps sprites clear of the near wall as well, and at the
water's edge feet stay ashore.
