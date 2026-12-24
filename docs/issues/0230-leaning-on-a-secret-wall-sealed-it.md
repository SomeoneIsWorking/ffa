---
id: 230
title: Leaning on a secret wall sealed it until the hero came back to the room
status: fixed
symptom: In 08(2,7) the hero walked up to the cracked wall and swung the Mattock; nothing opened, however often.
tags: love,story,secret-wall,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

An unseen keeper stands in each secret wall and opens it when it dies. A hero who walks into the keeper takes it away, which is meant for the
way back through an open wall. FFA's hero stops 16 pixels before the shut wall, just out of touch. The remake's may come a few pixels nearer
and touched the keeper through the wall; then nobody was left to open it.

## Fix

`love/app/secret_wall.lua`: nobody touches a keeper whose wall is shut.

## Test

`love/app/secret_wall_selftest.lua` leans on the wall of 08(2,7) at 17 places. Found by the scripted player (plan 0192).
