---
id: 197
title: A companion stayed behind at a door
status: resolved
symptom: After walking through a door the companion stood outside the room that the player had entered.
tags: love,companion,S010
created: 2026-12-23
updated: 2026-12-23
state-items: S010
---

## Cause

The companion takes the player's place on entering a room, and a joined doorway puts that place outside FFA's playfield, in the wall.

## Fix

`love/app/follower.lua` keeps the entry place within `love/game/playfield.lua`, the bounds pushed objects already used.
`love/app/follower_selftest.lua` covers it.
