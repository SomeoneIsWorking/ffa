---
id: C034
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py#predict
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

The DX patch's per-cell CGB palette is a function of the TILE INDEX through two tables: attr = image[bank $12][ ((([$DC00] + $41) << 8) | [$DA00 + tile]) - $4000 ]. $DA00 is a 256-byte WRAM table mapping tile to a page offset; [$DC00] selects which page of bank $12 the scene uses.

## Evidence

Writer found with --watch $9c22 (bank 12:$4095/$40be) and read with FFA_BANK=12 FFA_IMAGE=dx scripts/ghidra-decomp.sh 4040. Verified by tools/extract/dx_attrs.py on two independent scenes with DIFFERENT page selectors: dx.state room (10,9) scroll (0,0), [$DC00]=$05 page $46 -> 320/320 room cells; and room (6,5) scroll (136,128), [$DC00]=$01 page $42 -> 320/320. The bank is not assumed: of the image's 64 banks exactly ONE ($12) satisfies all 42 (tile,attr) pairs of the first scene. A flat metatile-indexed byte table was searched for across all 1048320 candidate offsets of the image and found NOWHERE, which is what ruled out the simpler reading.

## What would falsify it

a room whose 320 cells are not all reproduced by the formula — in particular a map other than $00, or a scene whose [$DC00] selects a page not yet seen. Also falsified if [$DA00] or [$DC00] turn out to live in a WRAM bank other than 1 on some scene, since the tool assumes SVBK 1.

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
