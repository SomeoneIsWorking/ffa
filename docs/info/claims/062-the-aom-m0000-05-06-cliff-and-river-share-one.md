---
id: C062
kind: claim
status: holds
created: 2026-08-21
tags: hd2d,authoring,reference,geometry,cliff
depends: data/diorama/rooms/00-05-06.scene, tests/world_tests.cpp
verified_at: 2026-08-21 12:35:20
reconfirmed: 2026-08-21
---

## Claim

In the AoM `M0000_05_06` reference geometry, the interior cliff is a zero-horizontal-footprint
boundary and its west end meets the river on the same z=5 cell boundary; the FFA diorama must not
leave the Game Boy cliff-facade cell visible as lower grass between them.

## Evidence

The parsed AoM `M0000_05_06.smdl` has a 300x240-unit room on a 30-unit cell grid. Its cliff material
draw contains vertical faces at local z=60 from x=60..240, stepping to z=90, z=120 and local z=150
at x=0..30. Its water and wave draw ranges begin at local z=150 and x=0..120. Thus the west cliff
and water share local z=150, or FFA cell boundary z=5; there is no 30-unit ground band between them.
The FFA room's seven existing cliff solids have matching one-, two-, three- and four-cell depths.
Placing them on their facade cells gives forward boundaries z=2..5, verified by
`tests/world_tests.cpp` and the top/perspective renders in `scratch/screenshots/layout-after-*.png`.
AoM vertices and textures remain outside the port and are neither committed nor consumed at runtime.

## What would falsify it

The AoM material/draw-range interpretation is disproved, the room correspondence is shown to be
wrong, or a top-down FFA render shows a nonzero ground band between the west cliff face and the
river while the authored front-boundary test still passes.

## Re-confirmed 2026-08-21

Verified 2026-08-21 after adding the west-terrace prop: the seven cliff placements and their tested z=2..5 forward boundaries are unchanged, while the separate tree shares cell (0,4). Full 14/14 CTest and the perspective room render passed.
