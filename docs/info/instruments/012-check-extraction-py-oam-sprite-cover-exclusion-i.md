---
id: I012
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

check_extraction.py --oam sprite-cover exclusion (instrument I008, exact mode)

## Validated by

Run against BOTH classes end to end. POSITIVE: on the clean tree both fixtures report every differing cell under a sprite — enemies 28/28 (11 sprites, 8x16), ingame 4/4 (2 sprites) — leaving 292 and 316 cells pixel-identical to SameBoy's own framebuffer with ZERO tolerance. NEGATIVE: four real mutations of render_room are all REJECTED on both fixtures — off-by-one tile graphics offset, quadrant swap, one wrong metatile, and a SINGLE FLIPPED PIXEL. The one-wrong-metatile case PASSED before this existed (its 4 cells hid under the 28 the sprites contribute), so this is a measured step change in sensitivity, not a refactor. The --selftest carries 8 assertions covering the OAM path in both directions (an 8x16 sprite covers exactly 2 cells, 8x8 covers 1, a hidden sprite 0, a cell under a sprite is excused, a cell away from one is NOT) and the selftest itself was mutation-checked: forcing tall=True makes it exit 1. DELIBERATE OVER-EXCLUSION: the whole sprite bounding box is excluded rather than the pixels it paints, because colour 0 is transparent and the priority bit can put a sprite behind the BG — over-excluding loses coverage, under-excluding would fail a correct rasteriser. Blind INSIDE the sprite boxes, exact outside, and the pass line says so.

## Known failure modes

(none recorded yet)
