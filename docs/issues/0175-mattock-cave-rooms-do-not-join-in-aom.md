---
id: 175
title: The Mattock cave's AoM rooms do not join, and 00(9,5)'s cave mouth has no AoM ground
status: open
symptom: In map $0D the player cannot walk between 0D(0,5), 0D(0,6) and 0D(0,7), and cannot reach 00(9,5)'s cave touch, so the cave is entered only at 00(9,6) and 0D(0,5) only by script_039b's load.
tags: love,world,terrain,maps,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Correspondence

Map $0D is registered to AoM M0011 (1x3) in `tools/aom_world_cache.py`: 0D(0,5) touch (8,1)
(script_039d) and 0D(0,7) touch (8,6) (script_039e) are the cells of M0011 (0,0) and (0,2)
`EvBoxOne("in_1", ...)`, and AoM's M0000_09_06 `in_2` (6,1.4) enters M0011 (0,2) where FFA's
script_039c (00(9,6) touch (6,1)) enters 0D(0,7). The three rooms are drafted and promoted
(`room_draft.py --map 0d batch 0,5 0,6 0,7`, 0 violations, 0 judged cells over 0.5 cell).

## Gap

- AoM has no floor across the seams. 0D(0,6) rows 0 and 0D(0,7) row 0 have no AoM floor, and the
  draft reports no seam opening between the rooms, so 0D(0,5)'s open south doorway (4,7)/(5,7)
  leads nowhere and 0D(0,6) is unreachable. FFA's door bytes are 0 there (open passages).
- AoM's M0000_09_05 `in_01` (the box over FFA's script_039b at 00(9,5) touch (6,4)) is commented
  out, and the authored 00(9,5) has no walkable cell at rows 0-4. FFA's other cave mouth is
  unreachable on foot.

`love/app/cave_route_selftest.lua` walks in at 00(9,6) and back, and reaches 0D(0,5) through
script_039b's own `$F4`.

## Proper fix

Find how AoM links M0011's rooms (a door object, a transition box or a separate collision layer)
in its map data, then draft the seams from that evidence. Do not invent the passages.
