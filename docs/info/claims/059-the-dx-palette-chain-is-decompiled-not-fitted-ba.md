---
id: C059
kind: claim
status: holds
created: 2026-08-12
tags: dx,palette,re
depends: tools/extract/dx_attrs.py#palette_selector_from_rom
---

## Claim

The DX palette chain is DECOMPILED, not fitted: bank $11:$4000 computes both selectors (attribute at bias $41, palette at $41+$20=$61) and bank $10:$4050 turns the palette selector into the address $4100 + sel*$40. There are TWO sentinels: 0 means block $1f, and $7f means a value computed at run time from live [$d7d4].

## Evidence

Read out of the DX image's own code, which no disassembly covers. bank $11:$4000: ld a,[$c400] / and $7f / add $41 / ld h,a / ld a,[$c401] / ld l,a / ld a,[hl] / ld [$dc00],a  — the attribute page; then ld a,h / add $20 / ld h,a / call $4020 / ld [$dc02],a — the palette selector. The 'add $20' to the high byte IS why the palette table sits $2000 later at bias $61, which had previously been found by fitting and is now derived. bank $11:$4020: cp $7f / ret nz / call $7f00. bank $10:$4050: cp $00 ... ld a,$1f (conditional on [$c00c] != 0), then srl a / srl a / add $41 / ld h,a / add a,a x6 / ld l,a, i.e. HL = $4100 + sel*$40 — the PAL_BASE formula, derived. bank $10:$40f0 is the same 0 -> $1f rule standing alone. CONFIRMED AGAINST THE RUNNING MACHINE: after a --goto-script warp, the value the ROM itself left in [$dc02] equals this derivation's table read on 4 of 4 rooms tested (map $0b (3,0)=0, $00 (1,0)=62, $0f (3,0)=46, $0f (1,0)=43), so the table and its indexing are right independently of what the palette loader then does with the value. World split: 985 rooms take the plain path, 109 the 0 sentinel, 6 the $7f computed path.

## What would falsify it

the $7f path resolving to something other than bank $11:$7f80[[$d7d4] + per-map base], or a settled room whose live [$dc02] differs from image[bank $11][((map+$61)<<8)|scene]. Also falsified if the [$c00c] condition on the 0 sentinel turns out to be false in normal play, which would mean some of the 109 rooms use block 0 after all
