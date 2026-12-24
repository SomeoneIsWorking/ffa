---
id: 212
title: Fish lived on land, and coming by boat to a room of water alone stopped the game
status: fixed
symptom: Riding the Chocobot north of Ish into 00(9,1) ended in "room random placement exceeded 16384 attempts". The sea's fish crawled over the meadows and beaches; bats stopped at every shore. A boat that turned at a shore half over the land could not get off it.
tags: love,world,npc,collision,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

Every creature asked the ground where it may stand, whatever its collision mode (issue 0166). 00(9,1) has no ground, so the
search for a fish's place there never found one. The boat's own steps asked all the water under it; FFA asks only the place
on the 8px grid the step leads to (`processPhysicsForObject` 00:06AD), so a boat may leave a shore it stands half on.

## Fix

- `Walkability.medium` gives an object what its collision mode moves over: a swimmer (mode 5) the water of FFA's own tiles
  (`love/world/water.lua`), a flyer (mode 3) the ground and the water between (`love/world/air.lua`), all others the ground.
  FFA's flyers also cross trees and rock; those stand tall here and stay in their way.
- `Water:floor_for_step` asks the place ahead.

## Test

`love/app/creature_places_selftest.lua`: in all 804 rooms that put a creature at a place of chance there is one for it, and
every place a fish may take is water. Found by the scripted player (plan 0192).
