---
id: 218
title: A chain thrown a little beside its post left the hero in the river
status: fixed
symptom: From the west bank at 00(14,6), 6 pixels off the post's line, the chain pulled the hero one tile and let go; he stood in the water for good.
tags: love,combat,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

Every record of the chain draws the player 16 pixels on and onto the 8 pixel grid. FFA's player stands on that grid whenever it
swings; the remake's may stand between two lines. The snap then moved the hero away from the post's line, and the next record
missed the post.

## Fix

A hero off the grid is drawn in line with the post the chain caught (`love/app/attack_effects.lua`).

## Test

`love/app/player_attack_selftest.lua` throws the chain over the river of 00(8,10) from beside the post's line as well. Found by the
scripted player (plan 0192).
