---
id: C037
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py
reconfirmed: 2026-08-12
verified_at: 2026-08-12 04:52:34
---

## Claim

The DX colour class stored in $DA00 IS the tile's index in the ROM's metatile table, so $DA00 is only the loader's slot->source record and the port does not need it. A room's whole attribute map follows from (map, roomX, roomY) plus the metatile grid: attr(quad) = image[bank $12][ ((page + $41) << 8 | metatile.tiles[quad]) - $4000 ], page = image[bank $11][ (((map & $7f) + $41) << 8 | (roomX << 4 | roomY)) - $4000 ].

## Evidence

tools/extract/dx_attrs.py --rom-only predicts 1920/1920 cells over SIX settled scenes with no VRAM tilemap and no $DA00 read at all. The identity class == rom_tile_index was measured directly at 320/320 on a settled scene. NEGATIVE controls: one metatile of the grid altered scores 316/320 and exits 1; the page forced to $46 (which differs from the right page on 20 of this room's 27 used tiles) scores 184/320. An unsettled frame is REFUSED rather than scored, because on a menu frame the identity scores 0/320 — the tilemap on screen is not the room's.

## What would falsify it

a settled room whose 320 cells are not all predicted. NOTE the weak spot: a passing score does not by itself prove the PAGE right — pages $42 and $4a are byte-identical over the 27 tiles one tested room uses, so forcing that wrong page still scored 320/320. Only a page that differs on the tiles in use discriminates.

## Re-confirmed 2026-08-12

Denominator widened past map $00, which was this claim's stated weak spot. Replaying scratch/saves/explore-20260806-205325.log from dx.state lands settled in MAP $03 room (4,1), a map and a page ($0a) neither the settled check nor the palette check had seen: 320/320 cells predicted from the ROM alone and 64/64 palette bytes matching CGB palette RAM. The settled check now spans two maps and three pages, and the harvest cross-check (C039) already spanned ten.

## Scope note added 2026-08-12 — this is the ATTRIBUTE chain, not the palette

Everything above concerns the per-cell palette INDEX: bank `$11`'s table at bias `$41`, feeding
bank `$12`. It is untouched by the palette-block work of 2026-08-12 and was re-confirmed against the
running machine on 4 of 4 rooms (see C035).

**The 8 RGB values behind those indices come from a DIFFERENT table**: a second 16x256 table in the
same bank at bias `$61`, with its own two sentinels. Assuming one selector serves both is precisely
what falsified C038 and mis-coloured 872 of the world's 1100 rooms. If you are here to answer "what
colour is this cell", you need C058 and C059 as well as this claim.
