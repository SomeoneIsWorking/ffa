---
id: 227
title: Opening the last enemy's chest lost what the room does once it is cleared
status: fixed
symptom: In 00(13,10) the last lizard left a chest right under the hero, who opened it at once; the chest with the Bronze Key never came.
tags: love,world,room,census,chest,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

The living enemies were counted while the opened chest's script ran. The count fell to zero there, the room's script was dropped because
another ran, and a count that stays at zero asks no second time. FFA counts nobody while a script runs (00:291A), so its count falls after it.

## Fix

`love/app/room_session.lua` and `love/app/room_flow.lua`: no count while a script runs or a chest is being opened.

## Test

`love/app/quest_area_selftest.lua`, `assert_waits_for_running_script`; it held the wrong rule before. Found by the scripted player (plan 0192).
