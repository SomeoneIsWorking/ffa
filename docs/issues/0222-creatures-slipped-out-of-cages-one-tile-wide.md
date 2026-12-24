---
id: 222
title: Creatures slipped out of cages one tile wide
status: fixed
symptom: In 02(0,6) the two creatures walked about among the trees round their plates, half a tile at a time.
tags: love,npc,collision,terrain,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A walker's feet are a point on the designed ground (issue 0184), so that the hero can brush past a corner. FFA asks both 8 px
columns under a creature (`checkObjectTileCollisions` 00:18C0), which keeps it off a neighbouring tree.

## Fix

`love/world/land.lua`: a creature on foot (collision mode 1) also needs FFA's live tiles open where it steps. One that already stands
where they are closed is let go wherever the ground leads. The hero's own steps are as before. The shield's push asks the same.

## Test

`love/app/creature_places_selftest.lua`. Found by the scripted player (plan 0192).
