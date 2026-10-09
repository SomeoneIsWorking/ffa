---
id: 179
title: Map $01 has no registered AoM counterpart, and its only proven room is the Kraken arena
status: open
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
| 01(1,7) | M0023 (5,0), local x 10..20 | proven, not importable | 00(0,14) touch (7,2) script_028c `$F4` to 01(1,7) tile (16,5) is M0000_00_14 `EvBoxOne("in_01",7,2)` to `mapjump(23,5,0,...)`. Both are the Kraken arena: FFA's room script_01c7 spawns boss 9 unless 05.6 and its defeated script writes `$4c` at (8,2) to open the exit to 00(0,14); AoM's M0023_05_00 is the Kraken battle and opens `out_01` at (18,4) to M0000 (0,14). |
| 01(0,7) | M0023 (5,0), local x 0..10 | proven, not importable | 01(0,7) touch (1,0) to 0B(3,2) is `EvBoxOne("in_1",1,4)` to M0023 (3,0); 0B(3,2) touch (8,1) back is M0023_03_00 `EvBoxOne("down_1",8,1)` to (5,0). |
| 01(0,0) (3,0) (4,3) (4,4) (6,7) | M0028/29/30, M0017 (0,6), M0022 (11,6), M0020 (7,0), M0031 (0,3) | lead only | boss names against AoM's debug boss-menu jumps; no door box compared |
| every other map-$01 room | none | no evidence | |

## Why it is not registered

- One AoM room models two FFA rooms (01(0,7) and 01(1,7)); a registration maps one FFA room to at most
  one AoM room.
- M0023 (5,0)'s collision lies at absolute AoM cells x 90..130; `tools/aom_world_import.py --aom-map 23`
  clips each room to its own grid cell and refuses the map ("sk1/M0023_05_00.scol has no collision
  inside its own room cell"). `--aom-map 24` fails the same way on M0024_01_09.
- The rows disagree: AoM's walkway is local row 5 and the arena six rows deep; FFA's bridge is row 3 with
  a three-row path north to 01(0,7)'s cave mouth. A whole-room offset cannot align both.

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
