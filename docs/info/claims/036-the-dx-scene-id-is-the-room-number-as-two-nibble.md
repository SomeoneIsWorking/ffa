---
id: C036
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py#predict
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

The DX scene id is the ROOM NUMBER as two nibbles: scene_id = (wRoomX << 4) | wRoomY. With that, the whole page chain is ROM data — attr = image[bank $12][ ((image[bank $11][ (((map & $7f) + $41) << 8 | scene_id) - $4000 ] + $41) << 8 | [$DA00 + tile]) - $4000 ] — and the only live input left is the 256-byte $DA00 table. It also implies a map holds at most 16x16 rooms.

## Evidence

Sampled at ten points along a replay: room (11,9) -> [$C401]=$b9, (7,5) -> $75, (6,5) -> $65, and on map $07 room (1,1) -> $11. tools/extract/dx_attrs.py now derives the page from wRoomX/wRoomY instead of reading $C401 and still predicts 320/320 room cells on three scenes across two maps and three different pages ($41, $42, $46). NEGATIVE control: adding 1 to wRoomX makes it print 'DISAGREES (rom says $09)', so the agreement is not by construction.

## What would falsify it

a room whose derived page disagrees with the live [$DC00] while the game is drawing that room correctly — dx_attrs.py prints both. A map with more than 16 rooms on an axis would also break it, since the nibbles would overlap.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: dx_attrs.py --harvest-check scores the ROM prediction at 7492/7520 cells over 94 harvested room-visits in 31 files spanning maps $00 $01 $02 $03 $04 $06 $07 $0d $0e $0f. The 28 disagreements are all map $07 room (1,1), the MINIMAP, at two cells. Corpus grew from 88 visits since the last confirmation and the new visits added zero disagreements. --selftest passes both classes (positive 320/320, negative 319/320 with the corrupted cell reported).

## Scope note added 2026-08-12 — this is the ATTRIBUTE chain, not the palette

Everything above concerns the per-cell palette INDEX: bank `$11`'s table at bias `$41`, feeding
bank `$12`. It is untouched by the palette-block work of 2026-08-12 and was re-confirmed against the
running machine on 4 of 4 rooms (see C035).

**The 8 RGB values behind those indices come from a DIFFERENT table**: a second 16x256 table in the
same bank at bias `$61`, with its own two sentinels. Assuming one selector serves both is precisely
what falsified C038 and mis-coloured 872 of the world's 1100 rooms. If you are here to answer "what
colour is this cell", you need C058 and C059 as well as this claim.
