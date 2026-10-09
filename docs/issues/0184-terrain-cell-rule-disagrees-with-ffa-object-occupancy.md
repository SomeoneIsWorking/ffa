---
id: 184
title: The terrain's cell rule puts an object half a cell south of FFA's occupancy row
status: open
symptom: With the Mattock cave re-drafted from AoM's real room placement, the player arriving by script_039c at 0D(0,7) source (136,112) stands on the blocked south wall row and cannot move.
tags: love,world,terrain,collision,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Reproduction

Re-draft the cave (`room_draft.py --map 0d batch 0,5 0,6 0,7`, 0 violations) and promote it, then run
`love/app/cave_route_selftest.lua` with the arrival step north asserted: script_039c places the
player at 0D(0,7) source (136,112), world (8.5, 7.0); the walk north is refused and the player stays
at y 112.

## Cause

`love/world/terrain.lua:Terrain:_surface` answers the cell `floor(z)`. A source Y is the object's OAM
anchor, 16 px below the sprite's top, and FFA's own probes take the object's lower 8 px row
(`$1822-$182F`, `love/game/room_touch_trigger.lua:Touch.probes`: D = floor(y/8) - 1), which is
metatile row `floor(z - 0.5)`. At y 112 FFA's row is 6 (the exit touch (8,6) is there) and the
terrain's is 7, AoM's wall row, so `floor_for_step` compares the wall level 0.5 against the floor 0.

## Size

Every authored landing was checked against its room file: only 0D(0,7) (8.5, 7.0) and the draft of
0E(6,2) (6.5, 7.0) land on a cell that is blocked under `floor(z)` and walkable under FFA's row.
Changing `_surface` alone to `floor(z - 0.5)` fails `love/world/terrain_climb_selftest.lua:32`
first: climb corridors, the rock closures (`closed` keys) and the tests' pixel thresholds are written
in the `floor(z)` frame.

## Proper fix

Move the terrain's object cell to FFA's occupancy row in one owner (`Terrain:_surface`,
`cell_walkable`, the closure keys and `climb_contains`), re-derive the climb corridors and the tests'
thresholds in that frame, then promote the cave re-drafts held in issue 0175.
