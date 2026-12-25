---
id: 161
title: Map $00 is mostly unauthored; its 61 authored rooms are AoM drafts in three unlinked regions
status: fixed
symptom: 61 of map $00's 256 rooms have terrain, all drafted from AoM's collision; as in AoM, the New Game spawn walks to story area (8,7) but not to (3,8) or (7,3), which need map or warp links that do not exist yet.
tags: love,world,terrain,authoring,aom,S015,S005
created: 2026-10-08
updated: 2026-10-09
state-items: S005, S015
---

## Coverage

- 61/256 rooms have a `data/diorama/terrain/00-XX-YY.terrain`, every one an AoM draft from
  `tools/room_draft.py`. The last eleven FFA-staged rooms, (3,5) (3,6) (4,5) (4,6) (5,5) (6,5)
  (6,6) (7,5) (7,6) (8,5) (8,6), are drafted, and four earlier drafts whose seams had been pinned to
  that staging are re-drafted: (9,5) carried FFA's level-0 strip at x=90 (AoM 5), and (3,4) (4,4)
  (5,4) carried the staged rooms' level-11/9 north rows as two-cell pads on vine tops (AoM 0..4).
- `00-map.terrain` is gone: the five supports (upper-west, upper-east, lower-east, southeast,
  northwest-contour) were FFA staging over the re-drafted rooms. A map without supports has no map
  file; both parsers refuse a map file without records. The staged rooms and their supports are
  the `tests/fixtures/terrain_long_cliff` fixture, which keeps the C++ support, facade,
  source-projection and vine tests and the Lua support-cap test.
- Re-drafting all 60 other rooms in one batch under the current rules passes and differs from the
  committed files only where batch order moves a seam ramp or a blocked level ((2,8)/(3,8),
  (7,3)/(8,3), (10,4)/(10,5), (4,4)/(4,5), (6,2)/(6,3)); the committed files stay.

## Regions

The shipping movement (props included) splits the authored rooms into the regions AoM has, with no
walking link between them. `love/app/authored_reach_selftest.lua` pins this: the spawn walks to
(8,7) and starts its entry story, AoM's route rooms (7,5) (8,5) (8,6) (8,7) are walkable from it,
and (3,8) and (7,3) each walk their own region, which shares no position with the spawn's.

- Spawn, 26 rooms (39 before): (6,5) (7,5) (8,5) (5,6) (6,6) (7,6) (8,6) (9,6) (10,6) (5,7) (6,7)
  (7,7) (8,7) (9,7) (10,7) (11,7) (12,7) (13,7) (7,8) (8,8) (11,8) (12,8) (13,8) (11,9) (12,9)
  (13,9). The shortest walk to (8,7) is (7,5) (7,6) (8,6) (8,7), 45 half-cell steps.
- (3,8), 13 rooms: (4,4) (4,5) (3,6) (4,6) (5,6) (3,7) (4,7) (5,7) (6,7) (2,8) (3,8) (4,8) (5,8).
  (5,6) (5,7) (6,7) are shared with the spawn's region at room level, split by the water strips.
- (7,3), 8 rooms: (6,2) (7,2) (8,2) (6,3) (7,3) (8,3) (8,4) (9,4).
- In none of these, 17: (5,2) (5,3) (3,4) (5,4) (6,4) (7,4) (10,4) (3,5) (5,5) (9,5) (10,5)
  (11,6) (12,6) (13,6) (2,7) (6,8) (3,9). They are parts of AoM components whose rooms are not all
  authored yet, or isolated: (7,4)'s level-6 shelf is a 12-cell island. AoM joins it to no
  neighbour; FFA's vine climbs in (7,5) up to level 6 were its only access and are gone with the
  staging.

## AoM's own connectivity

Over the whole M0000 cache (`tools/aom_cell_classes.py` classes and joins, water blocked):

- the spawn cell (77,44) is in a 3202-cell component over 63 rooms, (5..14, 5..15), which holds
  (8,7);
- (3,8) is in a 2140-cell component over 55 rooms, (0..6, 4..15). It is separated from the spawn's
  only by 17 one-cell water strips at -0.5: world cells (51,53) (52,53) (53,54) (53,55) (53,56)
  (54..61,57) (62,58..61) in rooms (5,6) (5,7) (6,7). Their top collision is `$04` water with no
  ground above it, and FFA blocks the same cells;
- (7,3) is in an 846-cell mountain component over 16 rooms, (6..9, 0..4), cut off by a band of `$02`
  cliff caps at levels 6..11 along world z 38..42. The one nearby vine, rails at x 68..69, z 43..44
  in (6,5) rising 0..7, tops out against `$02` caps.

In AoM the start region reaches the poison-gas area and the mountains only after about half the
game, through other maps and warps. Linking these regions is map and warp work, not terrain.

## Joins use each cell's floor

A cell whose ground holds two floors (a cliff foot under a terrace) joined its neighbours through
either, so the solver drew a "sloped ground" climb from the foot's neighbour straight onto the
terrace: in (7,5), 0 to 4 at (0,1) and (4,1), 0 to 5 at (5,1), 0 to 3 at (6,4) twice and (6,5);
in (8,5), 2 to 3 twice and 2 to 5. AoM's ground does not rise there. `aom_cell_classes.AomWorld`
now defines a cell's floor as its ground connected to the sample nearest its level and joins cells
only through floors; `tools/room_draft.py --selftest` covers a terrace with a foot and a gentle
ramp. All 61 committed rooms pass `room_draft.py check` under the rule.

## Agreement with AoM

`tools/aom_room_reference.py compare` (world frame, tolerance 0.5 cell) over the 61 rooms: 4872
judged cells, 24 (0.5%) over tolerance, 52 rooms with every judged cell within it (before: 382
over, 41 rooms). None of the 24 is in a room drafted here except one cell each in (4,4) (1.47) and
(5,4) (0.53); the rest are (8,2) 7, (8,3) 7, (2,8) 3, (5,8) 2, (3,9) (6,2) (10,5) 1, all at most
1.5.

AoM walkability against FFA open land (the size of issue 0164) over all 61 rooms, 4880 cells: both
walkable 1831, both blocked 1861, AoM only 987, FFA only 201, so 1188 cells (24%) disagree.

## Review decisions (15 drafts, 74 flags)

- Mixed cover, 53 cells: majority rule, as before (cliff and obstacle edges 7/16 or 9/16 across).
- Conflicting ground heights, (7,5) (0,1) (4,1) (5,1) (6,4) (6,5) and (8,5) (6,7): the cell keeps
  the floor at its level (the terrace); the foot is not a ramp (above).
- No AoM floor, (7,5) (9,0) (9,1) and (3,4) row 0 x 0..5: blocked.
- Climb channel without a walkable top, (6,5) (8,3) and (5,4) (6,1): the vine ends on `$02` caps,
  no climb.
- Narrow passage, (4,4) (1,6) and (5,4) (2,3): 1 of 16 edge samples, not a join.
- Ground stacked over ground, (9,5) (6,7): top kept.
- Seam conflict, (8,5) (5,5) / (8,6) (1,0): the level-2 floor meets a level-2 cell across the seam
  AoM does not join there; both are in one AoM region, so no regions merge.

## Next

Link the regions the way AoM does (the maps and warps the story uses), then continue drafting
outward over each region's AoM component.

## Closed (2026-12-26)

Settled another way: the whole overworld is designed by hand in `data/diorama/stages/00-*.stage` (plan 0188), and the drafts this issue
counts no longer make the world.
