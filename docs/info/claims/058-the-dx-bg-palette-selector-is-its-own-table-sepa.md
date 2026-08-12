---
id: C058
kind: claim
status: holds
created: 2026-08-12
tags: dx,palette
depends: tools/extract/dx_attrs.py#palette_selector_from_rom
---

## Claim

The DX BG palette selector is its OWN table, separate from the attribute page: bank $11 holds two 16x256 tables of identical shape, the attribute page at bias $41 and the palette-block selector at bias $61, both indexed [(map & $7f) + bias][scene_id]. The scene's 8 BG palettes are the 64 bytes at bank $10, $4100 + pal_sel * $40.

## Evidence

Found by exact-block search, not by guessing: three settled live CGB-palette dumps each match exactly ONE 64-byte run in the whole 1 MiB image, all of them aligned blocks of the bank-$10 table (indices 32, 29, 0) — so the palettes were never transformed, only mis-indexed. Searching the image for a base whose [map][scene] satisfies all three truths at once returned bank $11:$6100, uniquely among page-aligned bases. Measured over every saved live palette dump with a map/room in its name — 11 of 15, on 7 of the 16 maps: the new table gives the true selector 11/11, the old one 6/11. dump_room's derived palette vs live CGB RAM went 192/352 colours -> 352/352. DENOMINATOR, corrected: the two tables differ on 872 of the world's 1100 real rooms (79.3%) and every one of the 16 maps is affected, so the fix recolours most of the world. Only 5 of the 11 dumps are DISCRIMINATING — the other 6 sit on rooms where the two tables happen to agree, which is an accident of which rooms had ever been dumped rather than a property of their maps, and is why this read as a two-map bug. 9 maps have no live dump at all.

Cross-checked downstream: the 109 rooms that resolve to selector 0 are the SAME 109 under both tables (zero rooms changed their zero-ness), so issue #51's finding that the white-on-black caves are the game's own picture survives this claim replacing C038.

## What would falsify it

a settled scene on any map whose CGB BG palette RAM is not byte-identical to bank $10's block for the bias-$61 selector — most valuable on the 9 maps with no live dump ($01 $02 $04 $05 $06 $07 $0c $0f), and on any second map where the two biases disagree
