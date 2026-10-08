---
id: 161
title: Map $00 is mostly unauthored, and the authored rooms are not staged against AoM
status: open
symptom: Only 50 of map $00's 256 rooms have terrain, 14 of those are unreachable from the New Game spawn, and 52% of the authored cells sit more than half a cell from AoM's floor.
tags: love,world,terrain,authoring,aom,S015,S005
created: 2026-10-08
updated: 2026-10-08
state-items: S005, S015
---

## Coverage

- 50/256 map-$00 rooms have a `data/diorama/terrain/00-XX-YY.terrain` (48 before the (3,7)/(3,8)
  pilot). 3 of the 21 story areas, (7,3), (8,7) and (3,8), have authored floor.
- From the spawn the shipping movement reaches 36 rooms (half-cell search over
  `Terrain:floor_for_step`). Authored but unreachable: (3,4) (4,4) (5,2) (5,3) (5,4) (6,2) (6,3)
  (6,4) (7,2) (7,3) (7,4) (8,2) (8,3) (8,4), so story area (7,3) is only reachable by placement.
- Before issue 0162 the spawn reached only (7,5) and (8,5): every climb was dead.

## Agreement with AoM

`tools/aom_room_reference.py compare` (world frame, 1/16 lattice, a cell judged when AoM floor covers
at least half of it, tolerance 0.5 cell) over the 48 rooms as they stood before the pilot:
3758 judged cells, 2016 (53.6%) over tolerance, 76 cells with no authored floor ((7,3) 14,
(7,4) 60, (7,5) 2). Only (7,5) and (7,6) keep every judged cell within 0.5; (6,6), (7,7), (8,7),
(11,8), (11,9) and (12,8) have 5–12 cells over. The ridge rooms (5,2), (5,3), (6,2), (7,2), (8,2)
and (9,5) disagree on every judged cell: whole-row bands with mean offsets from -6.9 to +10.5
levels. The source frame tells the same story (3118 judged, 1641 over, 52.6%). These rooms were
hand-staged, so the numbers are a review queue, not a defect list; none was rewritten.

The pilot: (3,7) has 9 cells over and (3,8) 5, every one an FFA-blocked cell (the hedge, half-tile
cliff corners) that AoM leaves at or near walking height; their headers say so. (3,6)'s
pond row moved from 0 to AoM's -0.5 so the pond is one blocked surface across the seam; its count
stayed 28. All 50 rooms after the pilot: world frame 3918 judged, 2030 over; source frame 3254
judged, 1710 over.

## Tolerance

0.5 cell: whole-level authoring rounds to the nearest cell. `aom_room_reference.py tolerance` shows
every judged cell of 13 of the 14 calibrated plateaus within it in the source frame (112/124 cells);
all 12 misses are component 1, the terraced (15,0) corner authored as one 2-cell plateau. In the
world frame every judged cell of (7,5) and (7,6), the rooms staged against AoM, is within 0.5.

## Drafting from AoM

`tools/room_draft.py` drafts a room from AoM's collision alone (README "Drafting a room"); FFA land is
reported beside it, not used. Draft plus check takes 0.3–0.7 s per room once a column of AoM is
sampled (about 3 s per new column; 12 s on the first room of a run, which loads the cache).

- Pilots: the (3,7) and (3,8) drafts pass the check and the App reach gate (161 half-cell steps).
  (3,7) differs from the committed file on 20 cells, (3,8) on 8, all where AoM and FFA disagree
  (8 and 4 cells AoM walks that FFA blocks; none the other way). Neither committed file passes the
  AoM-derived App contract until its draft is promoted; the committed (3,7) climbs also use
  half-width 0.5, which the corridor check rejects.
- The 14 unreachable rooms, 8 reachable neighbours and the pilots (24 drafts): 22 pass. (7,5) and
  (8,5) fail only where `00-map.terrain` supports authored for the old layout override drafted cells
  or walk into cells AoM blocks.
- Unauthored ring (2,7) (2,8) (3,9) (4,7) (4,8) (5,8) (6,8) (7,8) (8,8) (9,7) (10,7) with the
  pilots: 12/13 pass; (9,7) fails against committed (8,7), which walks a cell AoM blocks. Spawn
  reach goes from 36 to 44 rooms.
- Re-drafting all 35 committed rooms: 30 pass; the 5 failures are cells `00-map.terrain` supports
  override (and blocked cells those supports let movement enter). The spawn then
  no longer reaches (3,8): AoM's room collision separates the spawn's lowland from the west by
  one-cell water strips at -0.5 (e.g. cells (52..54,53), (54..61,57)) with no bridge surface. The
  drafts flag them as possible crossings; the crossing is not decidable from collision alone.
  AoM's own movement step (`src/app/native_world_navigation.cpp`: floor mask `$07` including water,
  1.0-cell step) would walk them, and also nearly every water and `$02` cap cell, so it cannot be
  the drafting rule as it stands.

## Next

Decide the water-strip crossings (and whether AoM carries bridges outside room collision), then
review and promote the pilot drafts with the App contract, re-draft the older rooms and their
supports, and continue outward in dependency order.
