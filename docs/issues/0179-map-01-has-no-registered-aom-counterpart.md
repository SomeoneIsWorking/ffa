---
id: 179
title: Map $01 has no registered AoM counterpart, and its only proven room is the Kraken arena
status: resolved
symptom: Map $01 loads offstage; the forest the Battle Axe opens has no AoM room proven for it, and the one proven correspondence cannot be imported.
tags: love,world,maps,aom,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Evidence

Door boxes against `$F4` targets, the method the terrain README's registrations use. The AoM side was
read from the player's own archive into gitignored `scratch/route-forest/map01/`.

| FFA room | AoM room | Status | Evidence |
|---|---|---|---|
| 01(1,7) | M0023 (5,0), local x 10..20 | proven | 00(0,14) touch (7,2) script_028c `$F4` to 01(1,7) tile (16,5) is M0000_00_14 `EvBoxOne("in_01",7,2)` to `mapjump(23,5,0,...)`. Both are the Kraken arena: FFA's room script_01c7 spawns boss 9 unless 05.6 and its defeated script writes `$4c` at (8,2) to open the exit to 00(0,14); AoM's M0023_05_00 is the Kraken battle and opens `out_01` at (18,4) to M0000 (0,14). |
| 01(0,7) | M0023 (5,0), local x 0..10 | proven | 01(0,7) touch (1,0) to 0B(3,2) is `EvBoxOne("in_1",1,4)` to M0023 (3,0); 0B(3,2) touch (8,1) back is M0023_03_00 `EvBoxOne("down_1",8,1)` to (5,0). |
| 01(0,0) (3,0) (4,3) (4,4) (6,7) | M0028/29/30, M0017 (0,6), M0022 (11,6), M0020 (7,0), M0031 (0,3) | lead only | boss names against AoM's debug boss-menu jumps; no door box compared |
| every other map-$01 room | none | no evidence | |

## Why it was not registered

- One AoM room models two FFA rooms (01(0,7) and 01(1,7)); a registration mapped one FFA room to at
  most one AoM room.
- The old importer assumed every AoM room is 300x240 units at its grid cell and refused M0023 and
  M0024; M0023 (5,0) is a 600x240 room starting at x 3000 (see Resolution).
- The rows disagree: AoM's walkway is local row 5; FFA's bridge is row 3, so 01(1,7) needs a two-row
  offset.

## Corrections to the earlier plan

- 01(1,7) is the Kraken arena, not the forest after the Battle Axe. That forest is map $01's component
  (2,4) (5,4) (2..5,5) (2..5,6) (2,7) (3,7), joined by the axe stairs at 01(4,5)/(4,6) and entered from
  0F(1,0), 0F(7,5), 0F(1,4)'s entry script and 04(5,0) to 01(5,7).
- 00(0,14) is not reachable on foot from the spawn with every tool: its touch cell sits in a four-room
  pocket 00(0..1,14..15) sealed by water in both FFA models; it is reached from 0B(7,6) or 01(1,7), or
  with Chocobot's water mode.

## Proper fix

Teach the importer to place an AoM room by its collision's real extent, add a sub-room registration
(an FFA room maps to a column range of one AoM room, with a row offset), and prove the forest
component's rooms from their own door boxes, starting with 0F's and 04(5,0)'s loads into map $01.

## Resolution

- `tools/aom_engine_rooms.py` reads AoM's own room placement, `roomInfo_NN` in the player's
  libmcfandroid.so (`MapJump` 003c8824, `RoomLocalToWorldX/Z` 003e3584/003e35b8, `MakeRoomMinMax`
  003e61b8): each room has a type with its own size, and M0023 (5,0) is a 600x240 room at x
  3000..3600, so its collision was never off its room. `tools/aom_world_import.py` places every room
  by that extent; M0000 and M0002 rebuild byte-identical.
- `Registration` maps an FFA room to a `RoomSource` (AoM map, room, cell offset), so one AoM room
  models several FFA rooms and rows shift: 01(0,7) is M0023 (5,0) +(0,4) and 01(1,7) is +(10,2),
  both proven by round trips in `docs/aom-correspondence.md`.
- Map $01's eight proven rooms are registered, drafted (0 violations) and promoted.

The forest after the Battle Axe still has no AoM evidence: map $01's forest rooms are reached by
entry and NPC scripts, not touch loads, and the census lists them under "No evidence".
