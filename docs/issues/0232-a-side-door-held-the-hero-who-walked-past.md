---
id: 232
title: A shut side door held the hero who walked along its wall
status: fixed
symptom: In 08(2,5) and 08(1,3) the hero, close to the west wall, could not walk down past the shut west door.
tags: love,world,door,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

FFA tests both tiles under a hero (00:18C0), so nobody stands half over a wall there. Our rooms allow it. From such a place a step along the
wall also touches the side door's tile, and the door's script ran on every step in place of the step.

## Fix

`love/app/room_door.lua` asks a door only when the hero walks into it.

## Test

`love/app/room_door_selftest.lua`, `walk_past`. Found by the scripted player (plan 0192).
