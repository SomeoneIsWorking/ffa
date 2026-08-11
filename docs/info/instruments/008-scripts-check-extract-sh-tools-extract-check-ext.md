---
id: I008
kind: instrument
status: trusted
created: 2026-08-11
---

## Instrument

scripts/check-extract.sh + tools/extract/check_extraction.py — the extraction gate: ROM-decoded room render vs SameBoy's own picture, pixel for pixel

## Validated by

VALIDATED AGAINST BOTH CLASSES 2026-08-11, and it FAILED the first time. Four corruptions of the rasteriser (quad order swapped, tile graphics address off by one tile, tile rows mirrored, tile rows flipped) are each rejected, and the clean tree still passes. Before the fix TWO of those four passed: the gate's only failure condition was the number of differing CLUSTERS, so the off-by-one produced 300 of 320 differing cells in ONE contiguous cluster and was reported as 'OK — the background renders identically'. It now also bounds the differing AREA at 80 cells of 8x8, which is derived rather than tuned — 40 hardware sprites of 8x16px is the most that overlays could possibly cover. --selftest asserts both directions (a 304-cell contiguous corruption is rejected, a 10-cell sprite scatter is accepted) and needs no ROM. KNOWN BLIND SPOT, reported by the tool itself on every run: a fixture whose scroll is not (0,0) SKIPS the pixel comparison entirely, so of the two fixtures only 'ingame' ever exercises the rasteriser at all. 'enemies' checks the metatile grid only and says so.

## Known failure modes

(none recorded yet)
