---
id: 221
title: Spells died at tree stumps, so a door in the Tower of Dime could not be opened
status: fixed
symptom: In 02(0,6) two creatures stand on plates behind trees. FFA has the player cut the trees and freeze them over the stumps. Here Ice ended at the stump.
tags: love,attack,magic,collision,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

An attack that flies asked whether the hero could stand on the tile. FFA asks each kind of flight for a bit of its own
(`checkTileCollision` 00:1936-1956): `$100`, `$400` and `$200` for modes 2, 3 and 4. Water, chasms and stumps carry them.

## Fix

`love/game/attack_object_tile_collision.lua` lets such a shot pass a tile with its bit, besides all ground.

## Test

`love/game/attack_object_tile_collision_selftest.lua`. Found by the scripted player (plan 0192).
