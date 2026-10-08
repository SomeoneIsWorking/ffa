---
id: 162
title: LÖVE climbs navigated along the world path, so every shifted vine was dead
status: resolved
symptom: From the New Game spawn the player could only reach rooms (7,5) and (8,5); no vine in (7,5) connected its levels.
tags: love,world,terrain,climb,S005,S015
created: 2026-10-08
updated: 2026-10-08
state-items: S005, S015
---

## Reproduction

A half-cell search from the spawn over `Terrain:floor_for_step` reached 140 positions in (7,5) and
(8,5) only. The (7,5) vine `climb 7.5 6  7.5 3   7.5 6.5  7.5 6.5   0 3  0.34` never allowed the
level-3 to level-0 step at z=46.

## Cause

`love/world/terrain.lua:Terrain:_parse_room` built the climb corridor from fields 6-9, the world
path. Navigation positions are source coordinates; the C++ owner `TerrainLayout::project_climb`
queries the guest path (fields 2-5) and uses the world path only for presentation. The (7,5) world
paths are points half a cell south of the level boundary, outside the 0.34 corridor.

## Fix

The parser takes the guest path. `love/world/terrain_climb_selftest.lua` fails on the old parser and
passes now; the spawn reaches 36 rooms, and `love/app/authored_reach_selftest.lua` walks it to (3,8).
