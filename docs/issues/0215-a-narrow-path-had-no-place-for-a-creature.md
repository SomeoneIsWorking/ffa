---
id: 215
title: Riding into a narrow path could stop the game
status: fixed
symptom: Riding from 00(11,4) into 00(10,4) ended in "room random placement exceeded 16384 attempts".
tags: love,npc,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

A creature at a place of chance keeps four half-tiles from the hero (`checkNpcPotentialPlacement` 03:4488). In that room, two tiles
wide where the hero comes in, there is no such place; FFA's own search has no end (03:454B).

## Fix

After all its tries the search takes the ground farthest from the hero (`love/game/room_spawn_transaction.lua`).

## Test

`love/app/creature_places_selftest.lua`. Found by the scripted player (plan 0192).
