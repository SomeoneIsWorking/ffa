---
id: C058
kind: claim
status: holds
created: 2026-08-12
tags: dx,palette
depends: tools/extract/dx_attrs.py#palette_selector_from_rom
reconfirmed: 2026-08-12
verified_at: 2026-08-12 21:22:40
---

## Claim

The DX BG palette selector is its OWN table, separate from the attribute page: bank $11 holds two 16x256 tables of identical shape, the attribute page at bias $41 and the palette-block selector at bias $61, both indexed [(map & $7f) + bias][scene_id]. The scene's 8 BG palettes are the 64 bytes at bank $10, $4100 + pal_sel * $40.

## Evidence

Found by exact-block search, not by guessing: three settled live CGB-palette dumps each match exactly ONE 64-byte run in the whole 1 MiB image, all of them aligned blocks of the bank-$10 table (indices 32, 29, 0) — so the palettes were never transformed, only mis-indexed. Searching the image for a base whose [map][scene] satisfies all three truths at once returned bank $11:$6100, uniquely among page-aligned bases. Measured over every saved live palette dump with a map/room in its name — 11 of 15, on 7 of the 16 maps: the new table gives the true selector 11/11, the old one 6/11. dump_room's derived palette vs live CGB RAM went 192/352 colours -> 352/352. DENOMINATOR, corrected: the two tables differ on 872 of the world's 1100 real rooms (79.3%) and every one of the 16 maps is affected, so the fix recolours most of the world. Only 5 of the 11 dumps are DISCRIMINATING — the other 6 sit on rooms where the two tables happen to agree, which is an accident of which rooms had ever been dumped rather than a property of their maps, and is why this read as a two-map bug. 9 maps have no live dump at all.

Cross-checked downstream: the 109 rooms that resolve to selector 0 are the SAME 109 under both tables (zero rooms changed their zero-ness). NOTE — the conclusion first drawn from that, "so issue #51's finding survives", is WRONG and was corrected within the hour: the 109 rooms are unchanged in their TABLE VALUE, but that value is a sentinel and none of them uses block 0 at all. See the section below.

## Confirmed and EXTENDED 2026-08-12 — a sentinel, and four independent maps

The original evidence rested on rooms that were largely non-discriminating, so four rooms were
picked BECAUSE the two tables disagree there, on four maps with no prior dump, and warped with
`--goto-script` (script run to `scriptOpCodeEND`):

    map $00 (1,0)   attr 1  -> 20/64      palette table 62 -> 64/64   NEW correct
    map $02 (1,0)   attr 10 -> 50/64      palette table 52 -> 64/64   NEW correct
    map $01 (1,0)   attr 24 -> 10/64      palette table 80 -> 64/64   NEW correct
    map $0f (3,0)   attr 19 ->  4/64      palette table 46 ->  5/64   NEITHER (issue #54)

**A table entry of 0 is a SENTINEL for block 31, not block 0.** Nine table-zero rooms across seven
maps ($05 (7,3), $06 (2,0), $08 (5,0), $09 (4,2), $0a (1,1), $0b (0,0), $0b (3,0), $0f (0,7),
$0f (4,5)) all have the game programme block 31, 64/64 bytes each. Not a stale palette: the pre-warp
palette is block 0 and the answer is 31. **The ROM code that performs this substitution has NOT been
found** — it is an empirical rule, recorded as such in `docs/re-frontier.md`, not a decompiled one.

Reading the sentinel literally is what made issue #51 report 109 rooms as white-on-black: block 0's
palette 0 is white `(31,31,31)` on black, so the wrong answer looked like a finding, and it was
"confirmed" by `--goto`, which never reprograms palettes and so returned the boot palette — block 0
again (instrument I019 now distrusted for palette questions).

Corpus after both fixes: **19 of 20 settled dumps exact, across 13 of the 16 maps**; the one failure
is issue #54.

## What would falsify it

a settled scene on any map whose CGB BG palette RAM is not byte-identical to bank $10's block for the bias-$61 selector — most valuable on the 9 maps with no live dump ($01 $02 $04 $05 $06 $07 $0c $0f), and on any second map where the two biases disagree

## Re-confirmed 2026-08-12

Re-verified 2026-08-12 after palette_selector_from_rom gained the two sentinels. Scored over the TRUSTED palette corpus only — captures made with --goto-script, after the eight older --goto captures were quarantined to scratch/pal/distrusted-goto/ because that instrument never reprograms palette RAM and agrees with a block-0 prediction by construction (I019 distrusted): 16 of 19 dumps byte-exact. The three that are not are individually accounted for and are NOT counter-evidence: S7-2-0-0 and S7-4-0-0 are the $7f computed path, which depends on live [$d7d4] and the ROM alone cannot supply; T-f-3-0 is issue #54, a run-time effect resting the scene on an effects-region block. Independently, the derivation is now GATED: check-extract.sh runs three DX fixtures and mutation testing shows reading the sentinel literally is rejected by $09 (4,2) alone, and taking the palette from the attribute table is rejected by $08 (4,4) and $00 (5,5) alone.

## PARTIAL RETRACTION 2026-08-12 — the sentinel half is withdrawn, the core is re-confirmed CLEAN

Everything above was measured through `--goto-script` while it was ALSO running a redundant
synthetic `drawRoomFromMap` call on top of the script (issue #57). Every dump in the corpus is
therefore a picture of the machine after a doubled load, not after the game's own one.

Re-captured through the fixed path:

    map $00 (5,5)   derivation 26   game programmes 26    MATCH
    map $0e (1,5)   derivation 29   game programmes 29    MATCH
    map $08 (1,4)   derivation 32   game programmes 32    MATCH
    map $08 (4,4)   derivation 32   game programmes 32    MATCH
    map $09 (4,2)   derivation 31   game programmes 234   DIFFERS

**WHAT STANDS, and it is this claim's actual subject:** the palette selector is its own table at
bias `$61`, distinct from the attribute page at `$41`. Confirmed on three maps through a clean path,
on rooms where the two tables DISAGREE, so the confirmation discriminates. The decompiled routine at
bank `$11:$4000` with its `add $20` is unaffected — that is code, not a capture.

**WHAT IS WITHDRAWN:** "a table entry of 0 means block `$1f`". The nine-room, seven-map measurement
behind it was entirely contaminated. The one sentinel room re-tested through the clean path
programmes block **234** — the same effects-region block the `$7f` computed path and map `$0f` (3,0)
produce. `PAL_DEFAULT = 31` therefore stands on the decompiled `ld a,$1f` at `$10:$405e` ALONE, and
that substitution is conditional on `[$c00c]`, which has never been characterised. Treat any
table-zero room as UNRESOLVED until re-measured. Issues #51 and #57.
