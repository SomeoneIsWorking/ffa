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

## Extended 2026-08-12 — it now covers DX colour, and that was mutation-tested

The gate's two fixtures were base-ROM replays, where the renderer falls back to four DMG shades. So
the whole DX colour path — two selector tables, two sentinels, the palette block, the per-tile
palette index and the 5-bit expansion — was **outside** it, which is how an expansion sitting one
value below the game on every channel stayed green (issue #56).

Three DX fixtures now run beside them, reached with `--goto-script` rather than replay logs, chosen
so each can fail for a DIFFERENT reason and so both room encodings appear:

    $09 (4,2)   TEMPLATE, palette selector 0 — the sentinel meaning block $1f
    $08 (4,4)   TEMPLATE, attribute 8 vs palette 32 — the two tables disagree
    $00 (5,5)   RLE overworld, attribute 1 vs palette 26 — disagree again

Five fixtures, all green: 312 of 320 cells pixel-identical on each DX room, every difference under
a sprite.

**Proved it can say NO**, by reintroducing each bug the fixtures exist to catch:

    sentinel read literally (#51)          $09 REJECTS, other two pass
    palette from the attribute table (#53) $08 and $00 REJECT, $09 passes
    old v*255//31 expansion (#56)          all three REJECT
    clean tree                             all three OK

`$09` passing the second mutation is CORRECT, not a miss: its two selectors hold the same value, so
it structurally cannot see that bug — which is exactly why the other two rooms are in the set.

Two traps recorded because both cost a run: `--rom` must be the DX IMAGE for these fixtures (the
machine runs the patched image, so its tile graphics must be decoded from it — the base ROM's
graphics against a DX screenshot reported 64 differing cells that were neither image being wrong),
and the room must actually DISPLAY (map $00 (1,0) and (10,9) come up blank after a warp despite
LCDC $e7 and scroll 0; a uniform picture is now refused as COMPARED NOTHING).
