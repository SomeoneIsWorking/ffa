---
id: 226
title: A snowman that could go no further held the hero for ever
status: fixed
symptom: In 04(3,2) the hero pushed a snowman against something; from then on no direction moved them.
tags: love,world,player,push,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A step once begun is walked to the next line of the 8 px grid, whatever the pad says. Against a snowman that does not give way the hero was put
back every tick, so the step never ended and no other could begin.

## Fix

`love/app/push_object.lua`: the step is over when the thing before the hero does not move.

## Test

`love/app/player_attack_selftest.lua`, `assert_snowman`; it fails without the fix. Found by the scripted player (plan 0192).
