---
id: 225
title: A flying monster's shot over some waters stopped the game
status: fixed
symptom: Near 0E(4,0) the game stopped with "projectile position must be finite and 1/16 aligned".
tags: love,world,projectile,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A shot had to start on a sixteenth of a tile in all three directions. Since bats cross water (issue 0212) one can shoot from the
height of the water below it, and a designed water may lie at -0.4.

## Fix

Only the place on the ground plan lies on FFA's pixels; the height is free (`love/game/npc_projectile.lua`).

## Test

`love/selftest.lua`, beside the other shots. Found by the scripted player (plan 0192).
