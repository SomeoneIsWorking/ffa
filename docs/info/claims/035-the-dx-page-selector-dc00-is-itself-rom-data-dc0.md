---
id: C035
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py#predict
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

The DX page selector [$DC00] is itself ROM data: [$DC00] = image[bank $11][ (((map & $7f) + $41) << 8 | scene_id) - $4000 ], i.e. bank $11 holds one 256-entry table per map, indexed by a scene id. The map and scene id are the FRONT PAIR of a 64-entry MRU list at $C400 maintained by DX bank $13 at $42e0.

## Evidence

Writer is bank 11:$4012, decompiled as DAT_dc00 = *(byte*)CONCAT11((\[$C400\] & 0x7f) + 0x41, \[$C401\]); the MRU list is bank 13:$42e0, which shifts (map, id) pairs through $C400 and matches on (wMapNumber ^ entry) & 0x7f. Verified on two live scenes by tools/extract/dx_attrs.py: scene A (map $00, id $a9) -> bank $11:$41a9 = $05, live [$DC00] = $05; scene B (map $00, id $65) -> bank $11:$4165 = $01, live [$DC00] = $01. Both then predict 320/320 room cells.

## What would falsify it

a scene where the derived page and the live [$DC00] disagree — dx_attrs.py prints them side by side and says DISAGREES rather than quietly using the live one. Also falsified by a map index above $0f, since (map + $41) would leave the 16 pages the $4000 window can hold.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: dx_attrs.py --harvest-check scores the ROM prediction at 7492/7520 cells over 94 harvested room-visits in 31 files spanning maps $00 $01 $02 $03 $04 $06 $07 $0d $0e $0f. The 28 disagreements are all map $07 room (1,1), the MINIMAP, at two cells. Corpus grew from 88 visits since the last confirmation and the new visits added zero disagreements. --selftest passes both classes (positive 320/320, negative 319/320 with the corrupted cell reported).
