---
id: 161
title: Map $00 is mostly unauthored, and eleven authored rooms are still FFA-staged
status: open
symptom: 61 of map $00's 256 rooms have terrain; 50 are AoM drafts, 11 are still FFA-staged, and the only walkable route from the New Game spawn to story area (3,8) runs through FFA staging that AoM's collision does not have.
tags: love,world,terrain,authoring,aom,S015,S005
created: 2026-10-08
updated: 2026-10-08
state-items: S005, S015
---

## Coverage

- 61/256 rooms have a `data/diorama/terrain/00-XX-YY.terrain` (50 before the AoM redraft). 50 are
  AoM drafts from `tools/room_draft.py`: the pilots (3,7) (3,8), 37 re-drafted rooms and 11 new
  ones, (2,7) (2,8) (3,9) (4,7) (4,8) (5,8) (6,8) (7,8) (8,8) (9,7) (10,7).
- Still FFA-staged: (3,5) (4,5) (4,6) (5,5) (6,5), which carry the spawn-to-(3,8) route (below),
  and (6,6) (7,5) (7,6) (8,5) (8,6), held by the `00-map.terrain` supports (below). In the full
  59-room batch the route rooms' drafts pass; every violation of the other five is a support
  override or a blocked cell a support raises to a walkable neighbour's level.
- From the spawn the shipping movement reaches 39 rooms (36 before): (7,4) (3,5) (4,5) (5,5) (6,5)
  (7,5) (8,5) (9,5) (3,6) (4,6) (5,6) (6,6) (7,6) (8,6) (9,6) (10,6) (3,7) (4,7) (5,7) (6,7) (7,7)
  (8,7) (9,7) (10,7) (11,7) (12,7) (13,7) (2,8) (3,8) (4,8) (5,8) (7,8) (8,8) (11,8) (12,8) (13,8)
  (11,9) (12,9) (13,9). Authored but unreached: (5,2) (6,2) (7,2) (8,2) (5,3) (6,3) (7,3) (8,3)
  (3,4) (4,4) (5,4) (6,4) (8,4) (9,4) (10,4) (10,5) (11,6) (12,6) (13,6) (2,7) (6,8) (3,9). (9,4)
  (10,4) (11,6) (12,6) (13,6) left the reach because AoM puts them in other components; (7,4) joined
  it only through the FFA vine climbs of held (7,5), which AoM does not have.

## AoM's own connectivity

Over the whole M0000 cache (`tools/aom_cell_classes.py` classes and joins, water blocked) the
spawn cell (77,44) belongs to a 3321-cell component spanning 65 rooms, (6..14, 5..15). Of the story
areas with floor:

- (8,7): reached, (7,5) (8,5) (8,6) (8,7).
- (3,8): not reached. It sits in a 2140-cell component over 55 rooms, (0..6, 4..15). The two
  components are separated only by 17 one-cell water strips at -0.5: world cells (51,53) (52,53)
  (53,54) (53,55) (53,56) (54..61,57) (62,58..61) in rooms (5,6) (5,7) (6,7). No bridge exists:
  their top collision surface is `$04` water at -0.5 with no ground stacked above it (only `$08`
  bank walls 0..1 high), and the highest visual surface over 4x4 samples per cell is -0.49. FFA
  blocks the same cells. Through those strips AoM's route would be (7,5) (8,5) (8,6) (7,6) (6,6)
  (6,7) | (5,7) (4,7) (3,7) (3,8). FFA's route instead runs along row 5, (7,5) (6,5) (5,5) (4,5)
  (3,5)/(4,6), where AoM has a river and lake at -0.5.
- (7,3): not reached. It sits in an 846-cell mountain component over (6..9, 0..4) with no shared
  edge, one-cell gap or climb channel to the spawn's component; a band of `$02` cliff caps at levels
  6..11 along world z 38..42 separates them. The one nearby vine, rails at x 68..69, z 43..44 in
  (6,5) rising 0..7, tops out against `$02` caps (6 at z 42, 8 at z 40..41), not ground.

Water and `$02` caps stay blocked (AoM's player never walks on water), so walking from the spawn to
(3,8) or (7,3) needs a connection M0000's collision does not hold: another map, a scripted
transition, or a crossing the product authors deliberately.

## Agreement with AoM

`tools/aom_room_reference.py compare` (world frame, tolerance 0.5 cell) over the 61 rooms: 4872
judged cells, 382 (7.8%) over tolerance, 41 rooms with every judged cell within it (before: 50
rooms, 3918 judged, 2030 over). 352 of the 382 are in the held FFA-staged rooms: (3,5) 75, (4,5)
63, (8,5) 62, (5,5) 49, (3,6) 28, (8,6) 25, (6,5) 23, (4,6) 15, (6,6) 12. The 48 newly promoted
drafts: 3834 judged, 30 over.

AoM walkability against FFA open land (the size of issue 0164) over those 48 drafts: both walkable
1457, both blocked 1413, AoM only 801, FFA only 169, so 970 of 3840 cells (25%) disagree; the
pilots add 12 AoM-only cells.

## Supports

`00-map.terrain` supports override `floor_at` where higher, boundary included, so a support always
overrides the edge of a lower drafted neighbour cell. The three (7,4) island supports were FFA
staging (AoM's (7,4) is a cliff at 11 with a level-6 shelf) and are removed; the C++ backdrop and
island presentation they exercised moved to `tests/fixtures/terrain_cliff_backdrop`. The other five
match AoM's levels inside (upper-west 4, upper-east 5, lower-east 3, northwest-contour 1;
southeast 1 except world column x=81, which AoM has at 2) but their boundaries fail the drafts of
(6,6) (7,5) (7,6) (8,5) (8,6), and the room levels now carry the same plateaus. Removing all five
leaves `00-map.terrain` empty, which the C++ loader refuses ("map terrain needs at least one
support ..."); that change is open.

## Review decisions (48 drafts, 221 flags on 220 cells)

- Mixed cover, 206 cells. Cliff and obstacle edges cross most of these cells 7/16 or 9/16 of the
  way, so the majority rule decides. 149 blocked-majority cells are cliff or `$02` edge halves (FFA
  blocks 137); 56 walkable-majority cells join their neighbours through the ground half (FFA blocks
  50); one, (10,5) (6,1), is a 53% islet in water with no join, walkable and unreachable. All kept.
- No AoM floor, (3,4) row 0 x 0..5: outside AoM's collision, blocked.
- Narrow passage, (4,4) (1,6) and (5,4) (2,3): 1 of 16 edge samples, not a join.
- Climb channel without a walkable top, (5,4) (6,1): the vine ends on `$02` caps, no climb.
- Ground stacked over ground, (9,5) (6,7) and (9,6) (6,1): the top ground continues the plateau;
  the lower ground is under a `$02` block. Top kept.
- Neighbour climb, (7,4) (3,7) and (6,7): the FFA vine climbs of held (7,5) land on AoM's level-6
  shelf; AoM has no climb there. Kept; they go when (7,5) is promoted.
- Seam conflict, (8,7) (0,0) and (9,7) (0,0): half-ground, half-`$02` cells whose obstacle half
  faces the west neighbour at the same level. A cell cannot express a half-cell obstacle; both sides
  are in one AoM region, so no regions merge.

## Next

Decide how the spawn reaches (3,8) (and (7,3)) given AoM's collision, then promote the five route
rooms; decide the empty `00-map.terrain` and promote the five support rooms; continue outward over
the spawn's AoM component.
