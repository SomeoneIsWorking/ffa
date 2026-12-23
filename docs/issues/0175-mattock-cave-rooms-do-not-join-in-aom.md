---
id: 175
title: The Mattock cave's AoM rooms do not join, and 00(9,5)'s cave mouth has no AoM ground
status: resolved
symptom: In map $0D the player cannot walk between 0D(0,5), 0D(0,6) and 0D(0,7), and cannot reach 00(9,5)'s cave touch, so the cave is entered only at 00(9,6) and 0D(0,5) only by script_039b's load.
tags: love,world,terrain,maps,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Correspondence

Map $0D is registered to AoM M0011 in `tools/aom_world_cache.py`: 0D(0,5) touch (8,1)
(script_039d) and 0D(0,7) touch (8,6) (script_039e) are the cells of M0011 (0,0) and (0,2)
`EvBoxOne("in_1", ...)`, and AoM's M0000_09_06 `in_2` (6,1.4) enters M0011 (0,2) where FFA's
script_039c (00(9,6) touch (6,1)) enters 0D(0,7). `docs/aom-correspondence.md` proves all three.

## Cause of the closed seams

The seams were an importer artifact. M0011's rooms are 330x270 AoM units (11x9 cells) and start at z
0, 270 and 540 (`roomInfo_11`, `tools/aom_engine_rooms.py`); the old importer clipped every room to a
300x240 grid cell, so each room's top row came from the room above and the rows across the seams
were lost. With the rooms placed by their real extent (`tools/aom_world_import.py`, M0011 cache
698154ac... -> f875e993...), `room_draft.py --map 0d batch 0,5 0,6 0,7` drafts open seams
0D(0,5) south (4..5,7) to 0D(0,6) to 0D(0,7) north (4..5,0), 0 violations, 80 judged cells, 0 over.

## Resolution

Issue 0184 settled the arrival: feet on the south wall row's edge stand on the row north of it. The
re-drafts are promoted (`room_draft.py --map 0d batch 0,5 0,6 0,7`, 0 violations each, then
`promote`); 0D(0,5) is unchanged, 0D(0,6) and 0D(0,7) open their seams at columns 4..5.
`love/app/cave_route_selftest.lua` walks in at 00(9,5), and after the Mattock clears rock (4,6) south
through the whole cave onto script_039e to 00(9,6), then back in by script_039c and north through 0D(0,6)
to 0D(0,5)'s doorway, closed by the redrawn rock. FFA's shrubs keep the spawn from 00(9,6)'s mouth.

00(9,5)'s cave mouth, which has no AoM box and no ground the spawn reaches, is issue 0185.
