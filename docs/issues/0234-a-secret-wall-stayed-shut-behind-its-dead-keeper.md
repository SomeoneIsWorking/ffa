---
id: 234
title: A secret wall broken while leaning on it stayed shut
status: fixed
symptom: Holding the way against a secret wall while the Mattock strikes, the wall's keeper dies and the wall stays shut until the room is left.
tags: love,world,door,script,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

The keeper's death runs the script that opens the wall. The shut door the hero leans on started its own script in the same tick, before it, and
a script that finds another one running is dropped.

## Fix

A death's script waits for the one that came in between (`love/app/room_touch.lua`, `start_waiting`), as long as the room is the same.

## Test

`love/app/secret_wall_selftest.lua`, `assert_press_while_leaning`. Found by the scripted player (plan 0192).
