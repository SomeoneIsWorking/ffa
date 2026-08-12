---
id: 53
title: Two maps' live palettes are not a ROM block — structure matches, intensities shifted
status: open
symptom: With the machine warped into map $08 (1,4) or map $0e (1,5), the CGB palette RAM matches the predicted selector block in only 10 of 32 and 7 of 32 colours, while six other rooms across five maps match 32/32.
tags: dx,palette,re,unsettled
created: 2026-08-12
updated: 2026-08-12
---

## What was measured

`--goto` puts the machine in a room by running the ROM's own loader, then `--dump-palettes` is
compared against `dx_attrs.palettes_from_rom(selector)`:

    EXACT      map $09 (4,2) sel 0 · $0b (0,0) sel 0 · $0a (1,1) sel 0
               map $00 (10,9) sel 5 · $03 (2,2) sel 10 · $0d (0,1) sel 8
    MISMATCH   map $08 (1,4) sel 8 -> 10/32
               map $08 (6,5) sel 8 -> 10/32
               map $0e (1,5) sel 4 ->  7/32

Map `$0d` (0,1) also predicts selector 8 and matches 32/32, so "selector 8 is wrong" is ruled out.
It is per-MAP, not per-selector.

## What it is not

* **Not a fade.** 45 settle frames after the warp changed nothing; 8 frames gave the same numbers.
* **Not an index error.** If the page table were being read one map off, the live palette would
  match some OTHER block exactly. It matches none — best case 13/32 across all 32 blocks.

## The shape of the difference

The STRUCTURE survives. Where the prediction repeats a colour across slots, the live palette
repeats a colour in exactly those slots — map $08's predicted `(14,14,23)` appears at pal1[1],
pal2[0] and pal3[1], and the live palette has `(16,25,22)` in the same three places. The
intensities differ, unevenly: map $0e pal0 is uniformly brighter than predicted, pal1 is not.

That reads like a runtime TRANSFORM of a block rather than a different block — a per-map tint, a
lighting state, or a second table applied on top.

## What has not been ruled out

**The warp itself.** `--goto` calls `drawRoomFromMap`, which is step 2 of the six-step
`loadMapInstantSequence`; steps 4 and 5 (`loadMapInstantFinalSetup`, `LoadMapEnd`) do not run. If
either touches palettes for some maps, this is an artefact of the instrument and not a fact about
the ROM. That is the first thing to test, and until it is tested this issue proves only that
something differs — not that the derivation is wrong.

The six rooms that match 32/32 went through the same warp, so whatever it is, it is not something
the warp does to every room.
