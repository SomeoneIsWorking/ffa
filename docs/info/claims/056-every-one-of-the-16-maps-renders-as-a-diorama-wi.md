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

## What would falsify it

any room outside these 32 showing a gross defect — this is 32 of 1100 rooms, 2.9%, and picking the most VARIED room of a map is not picking the most likely to be broken. A uniform room with one badly authored tile repeated 80 times would not be in this sample.
