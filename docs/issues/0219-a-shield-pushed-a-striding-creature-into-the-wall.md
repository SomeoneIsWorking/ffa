---
id: 219
title: A shield pushed a striding creature into the wall, where it stood for good
status: fixed
symptom: In the room of the two plates (map $0B, 4,6) a knight struck by the shield beside a wall slid into the wall row. Nothing reached it there, so it could not be frozen and pushed onto a plate.
tags: love,npc,shield,collision,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

FFA asks for walls only when an object stands on the 8 px grid along both lines (`processPhysicsForObject` 00:0749, 00:071A). A
creature in the middle of a stride to the side is off it, so a push by the shield (03:46B8) meets no wall. The original has the same
fault.

## Fix

`love/game/player_shield_contact_reaction.lua` asks for the wall at the two places of the grid such a creature is between. With a
wall at either, it is not pushed. All other pushes go as FFA's do.

## Test

`love/game/player_shield_contact_reaction_selftest.lua`. Found by the scripted player (plan 0192).
