---
id: 177
title: Map $01's forest has no authored world, and the Battle Axe shop does not open
status: open
symptom: The story route past the Mattock cave reaches the Battle Axe shop interior but cannot buy, and map $01 loads offstage.
tags: love,world,maps,shops,S005,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S007, S015
---

## Battle Axe shop

From the New Game spawn the player walks to 00(12,7)'s touch (4,3) (127 half-cell steps from below,
`scratch/route-cave/shop_probe.lua`); script_03a1 loads 02(0,0) with location 1, already authored by
room identity. The shopkeeper's sOPEN_SHOP `$F6` is one of the opcodes that refuse by name.

## Map $01

The only map-$00 room that loads map $01 is 00(0,14): touch (7,2), script_028c, `$F4` to 01(1,7)
tile (16,5). AoM's M0000_00_14 `EvBoxOne("in_01", 7, 2)` is the same box and jumps to M0023 room
(5,0). That is the first correspondence for a map-$01 registration (FFA (1,7) ↔ M0023 (5,0)); the
other map-$01 rooms still need their own evidence.

Map $00's rooms between the current authored region and (0,14) are unauthored (0161), so the route
cannot reach the forest on foot yet.

## Proper fix

Author map $00 toward (0,14), import M0023, prove each map-$01 room's AoM room from its door boxes,
register and draft them, and port `$F6`.
