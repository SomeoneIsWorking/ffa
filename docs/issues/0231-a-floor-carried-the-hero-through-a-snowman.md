---
id: 231
title: A moving floor carried the hero through a snowman
status: fixed
symptom: In 08(2,5) a snowman held the plate down and the door stood open; the floor carried the hero through it over the plate, and the door shut.
tags: love,world,snowman,slide,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A hero on whom a snowman was made may walk off it, so a snowman only stopped one who faced it. On a moving floor the hero goes one way and
faces another.

The same push also began the ride wrong. Pushing sets the hero back a pixel, so a moving floor took the hero between two lines of the
8-pixel grid; at two pixels a tick such a ride meets no line and never ends. The hero was carried on over still floor and shoved the snowman off
the plate. FFA asks the floor only on the grid, and a step once begun goes on until it gets there (moveObject 00:09C5).

## Fix

`love/game/simulation.lua` begins a ride only on a line of the grid, and a hero set back by a push walks the begun step to its end.

`love/app/push_object.lua` asks which way the hero moved. A snowman that cannot be pushed ends the ride for a tick, so the pad leads away from it.

## Test

`love/app/player_attack_selftest.lua`, `assert_snowman`, and `love/app/player_slide_selftest.lua`, `assert_stride`. Found by the scripted player (plan 0192).
