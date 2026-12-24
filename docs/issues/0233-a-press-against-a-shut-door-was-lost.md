---
id: 233
title: A button pressed while leaning on a shut door was often lost
status: fixed
symptom: In 0B(2,6), holding right against the secret wall, every other press of the Mattock's button did nothing.
tags: love,input,door,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A shut door runs its script on every other tick while the hero leans on it. A script owns its tick, and the presses of that tick went with it:
the Mattock, a swing, the menu.

## Fix

`love/app/modal_ladder.lua` hands the presses on to the next tick when a script came and went within one and no window took them.

## Test

`love/app/secret_wall_selftest.lua`, `assert_press_while_leaning`. Found by the scripted player (plan 0192).
