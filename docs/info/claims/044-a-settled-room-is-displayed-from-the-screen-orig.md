---
id: C044
kind: claim
status: holds
created: 2026-08-12
tags: extract,render,gotcha
depends: src/probe/room_harvest.cpp#observe_room, tools/extract/check_extraction.py#main
reconfirmed: 2026-08-12
verified_at: 2026-08-12 21:22:40
---

## Claim

A settled room is displayed from the SCREEN origin whatever SCX/SCY is, so a tile-aligned scroll needs no special handling — it records where the room sits in the wrapping tilemap, not where it sits on screen

## Evidence

The BG map is 32x32 tiles and wraps; a room is 20x16 tiles. The game writes each room somewhere in that map and sets SCX/SCY so the room's top-left lands at screen (0,0). Verified by DELETING the 'scroll must be (0,0)' skip in tools/extract/check_extraction.py and comparing the 'enemies' fixture, which sits at SCX=$a0 SCY=$00 (tile-aligned, scroll_direction 0): 20480 pixels compared, 292 of 320 8x8 cells pixel-IDENTICAL to SameBoy's own framebuffer, the 28 that differ forming 6 clusters of actual sprites on a fixture named for its enemies. No offset, roll or reindex was needed — the naive origin comparison simply works. Independently confirmed on the harvest path: src/probe/room_harvest.cpp had the same '== 0' test and recorded NO palette column for 3 of 6 rooms on a 4000-frame dx.state run; replacing it with a tile-aligned test plus the wrapped tilemap offset (tx0 = SCX/8, & 31) gives 6 of 6, and dx_attrs.py --harvest-check scores the 6 new room-visits at 480/480 cells agreeing with the ROM prediction — so the recovered columns are CORRECT, not merely present. The corpus went 88 -> 94 room-visits, 7040 -> 7520 cells, with zero new disagreements.

## What would falsify it

if a settled room is found whose picture is NOT at the screen origin — i.e. a frame with scroll_direction 0, SCX%8==0, and the room's art offset from screen (0,0) — this is wrong and the comparison needs a roll after all. The DISTINCTION that must survive: a scroll that is NOT a multiple of 8 genuinely cannot be sampled per cell (a cell straddles two tilemap entries) and both call sites still refuse those; do not weaken that into 'scroll never matters'. Note the pixel comparison was run against a fixture WITH sprites and one with almost none (28 vs 4 differing cells), so it is not one-case.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 after commit 18711c3 edited check_extraction.py's main (the OAM sprite-cover exclusion). ./scripts/check-extract.sh passes on both fixtures with the stricter zero-tolerance path: enemies at SCX=$a0 reports 28 of 28 differing cells under a sprite and 292 cells pixel-identical, ingame 4 of 4 and 316 identical. The tile-aligned-scroll comparison the claim asserts is exactly what those runs exercise, and it now runs with NO area tolerance at all — a stronger test than the one the claim was originally verified against.

## Re-confirmed 2026-08-12

Re-verified 2026-08-12 after check_extraction.py#main changed. The scroll logic itself was not touched, and the fixture that proves this claim still passes: the 'enemies' fixture sits at wVideoSCX=$a0 (tile-aligned, non-zero) and is compared rather than skipped, giving 292 of 320 cells pixel-identical with every difference under a sprite. Also exercised in the other direction by the three new DX fixtures, which report scroll $0 and are compared the same way, so a settled room is compared whatever its SCX.
