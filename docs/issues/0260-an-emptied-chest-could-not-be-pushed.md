---
id: 260
title: An emptied chest could not be pushed, and pushed things went through each other
status: fixed
symptom: The hero stood before an emptied chest as before a wall; two snowmen could be pushed into one place.
tags: love,world,snowman,chest,S007
created: 2026-12-25
updated: 2026-12-25
state-items: S007
---

FFA's emptied chest has the snowman's own class ($A9): it is pushed the same way and holds a floor switch down. Pushing looked through the
room's people and monsters only, and chests are kept apart from them.

A pushed object asks what it meets (checkNpcsForCollisions 02:4247): another that can be pushed, or an enemy behind its shield, stops it
(00:2D22, 00:0A33); it goes through people and monsters. Ours was stopped by nothing. One that already stands in another may be pushed off
it here, where FFA leaves both stuck.

## Fix

`love/app/push_object.lua`. `love/app/push_object_selftest.lua` pushes a snowman and an emptied chest onto the real plate of 08 (2,5), which
opens the south door for each, and the one against the other.
