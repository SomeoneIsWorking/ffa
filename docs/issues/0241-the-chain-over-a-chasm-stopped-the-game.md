---
id: 241
title: Flying over a chasm on the chain stopped the game
status: fixed
symptom: Outdoors, as at 01(1,3), the game ends with "player has no authored presentation surface" while the chain pulls the hero over a gap; arrows and flyers over such a gap are not seen.
tags: love,render,crash,chain,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

`Stage:lift` places what stands on ground somebody walks, and over a chasm there is none. The story player's runs draw nothing, so they
passed; the film of the whole game (plan 0196) stopped there.

## Fix

`Stage:over` places a flyer between the ground on either side. It throws no shadow at its feet there. The scripted player now asks at
every step whether the picture has a place for the hero (`tools/story/run.lua`), filming or not.
