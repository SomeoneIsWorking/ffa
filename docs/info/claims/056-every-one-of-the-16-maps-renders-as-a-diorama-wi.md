---
id: C056
kind: claim
status: holds
created: 2026-08-12
tags: hd2d,render,verification
depends: data/diorama/shapes.txt
---

## Claim

Every one of the 16 maps renders as a diorama without a gross shape defect, checked by eye on the two most metatile-varied rooms of each

## Evidence

32 rooms (two per map, picked by distinct-metatile count, not by hand), rendered with --rom-room --dx and montaged: scratch/screenshots/weave/sweep-all-maps-final.png. Re-run after the session's placement changes: 9 of 32 changed, 0 regressed. The two map $01 rooms that looked like giant striped slabs are a CASTLE — gate towers, central stair, crenellated wall, conifers on the approach — and read correctly; the striping is paint=tile smearing the tower's masonry down its vertical faces, which is the documented convention. The three white-on-black cave rooms are issue #51, left unsettled.

## Second sweep, closing this claim's own stated blind spot

The falsifier below said a UNIFORM room with one badly authored tile repeated eighty times would
not appear in the varied sample. So the complementary sweep was run: the two rooms of each map with
the highest single-metatile DOMINANCE — 32 more rooms, five of them 80/80 one tile
(`00 (2,15)`, `07 (2,0)`, `07 (2,1)`, `0e (6,4)`, `0e (6,5)`, `0f (0,7)`, `0f (4,5)`).
Montage: `scratch/screenshots/weave/sweep-uniform.png`. **No defect in any of the 32.** The room
decoder reported 0 failures across every map while picking them, so nothing was silently skipped.

64 of 1100 rooms have now been looked at, 5.8%, from both ends of the variety distribution.

## What would falsify it

any room outside these 64 showing a gross defect. Both samples are chosen by a property of the
GRID — most distinct metatiles, or most dominant one — and neither is chosen by anything to do
with whether a tile is well authored. The middle of the distribution is untouched, and a defect
confined to a tile that is never a room's most common and never in its most varied rooms would
not appear in either.
