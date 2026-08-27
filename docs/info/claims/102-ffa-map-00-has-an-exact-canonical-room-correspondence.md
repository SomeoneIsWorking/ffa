---
id: C102
kind: claim
status: holds
created: 2026-08-28
tags: terrain,aom,registration
depends: tools/map_world_correspondence.py#correspondence_window
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:46:08
---

## Claim

FFA map `$00` has an exact canonical room correspondence to AoM M0000: FFA room `(x,y)` maps to
`M0000_xx_yy` for all 256 FFA rooms, while AoM row `y=16` is appended south of the FFA crop.

## Evidence

I028 decoded the complete 16x17 AoM visual grid, clipped every room-state mesh to its named cell,
and retained 256/256 exact mappings across the canonical 16x16 FFA world. Its full atlas uses
identical bounds and grid lines for FFA source, AoM elevation projection, and AoM world plan.

## What would falsify it

A complete registered decode finds a different FFA-to-AoM room coordinate, or a deliberately
misplaced lookalike mesh survives named-cell ownership clipping.

## Re-confirmed 2026-08-28

Commit 9f0f17c includes I028. Its real full-world run mapped 256/256 FFA rooms to canonical M0000 room names after named-cell clipping and retained 141400/146239 visual triangles inside the FFA crop.
