---
id: 50
title: raise= on a shaded object makes a comb, and the worst-looking cells were mis-read tiles
status: fixed
symptom: The overworld diorama looked awful — every tree a bundle of stalks, every cliff a forest of grey pillars with daylight between them, and water standing up out of the lake.
tags: hd2d,authoring,shapes,voxel,models,outdoor,town
created: 2026-08-12
updated: 2026-08-12
---

## The symptom

Rendered `map $00 (0,8)` and `(5,6)`: the cliff masses were combs of separate pillars, the `$47`
trees were hairbrushes, and low brown stumps stood along the shore. Screenshots in
`scratch/screenshots/weave/base-*.png` (before) and `w2-*.png` (after).

## Two distinct causes, and neither is "the voxel technique is wrong"

**1. `raise=` assumes the tile's colour indices split into OBJECT and FLOOR. On a shaded object
they do not.** `raise=1,2,3` leaves index 0 flat. That is right for a tree drawn over plain grass,
where index 0 *is* the grass. It is wrong for a craggy cliff face, where index 0 is the SUNLIT TOP
of each crag — scattered right across the tile. Dropping it punches holes through the middle of
the object and leaves the rest standing as separate columns. No choice of `raise=` fixes it,
because the tile's light and dark are **shading**, not object-and-floor. Issue #49 already proved
the mask cannot be derived; this is the stronger statement — for a shaded solid there is no
correct mask at all, and the height has to be authored as a model.

Hand-woven replacements, all `paint=tile` so the surface is still the game's own pixels:

    cliff.vxt      a plateau, top broken a voxel or two, IDENTICAL in every copy so
                   adjacent cliff cells butt together without a seam
    broadleaf.vxt  a broad crown, blunter than conifer.vxt and taller than bush.vxt
    boulder.vxt    a squat dome with a shoulder — the one thing about a rock that a
                   top-down tile cannot say is that it is round
    barrels.vxt    two cylinders with a rim proud of the lid, not touching
    thicket.vxt    a rosette, falling in NOTCHED steps so the blade gaps survive

**2. Three tiles were authored from a guess at what they depict, and the guess was wrong.** Looking
at them (contact sheet, `metatile_sheet.py --map 00 --room 0,8`) settled all three in one glance:

    $5b  authored 'low growth', voxel h=0.30    it is WATER — blue ripples.  151 cells were
                                                standing up out of the lake
    $7c  authored 'low scrub',  voxel h=0.40    it is plain grass with a few tufts
    $4f  authored 'stones',     voxel h=0.40    it is two barrels standing on grass
    $64  authored 'canopy',     voxel h=1.20    it is a cliff face with a grass fringe

`$51` had no outdoor line at all and fell through to the `*` room-border block, which drew 665
cells of solid cliff as a 0.34 kerb — the same shape of mistake as issue #48, in the other
direction.

## The same mis-reading in the town tileset ($0e/$0f)

Rendering one town room found the identical class of bug, twice over:

    $79 $06 $07 $16 $17   authored 'wall', h=1.15   they are WATER. The river through
                                                    map $0e stood up as a blue slab
    $64                   authored from a colour    it is SKY. $53/$54/$63/$64 are a 2x2
                          histogram, h=1.15         cloud block, the void past a
                                                    battlement. 519 cells, a step in mid-air
    $53 $54               no town line at all       fell through the `*` room-border block
                                                    and drew clouds as 0.34 kerbs

Town does not use `$50..$55` as room borders either — in this tileset they are black filler,
brick, cloud and a grass slope. That is now the SECOND tileset where the `*` block reached into
indices that mean something else (issue #48 was the first), and the pattern is worth stating:
**the `*` block is only safe for indices whose STRUCTURAL role is the same everywhere, and
whether that holds has to be checked per tileset, by looking.**

The black tiles ($03 $0c $11 $12 $21 $22 $23 $2f $30 $3f $40..$42 $50 $51) were checked too and
left alone: rendered in the blackest town room, map $0e (4,6), they read as a flat dark void
beyond the wall, which is what they are.

## What to take from this

* **A `raise=` subset is a claim that the tile is an object ON a floor.** If the tile is a shaded
  solid that fills its cell, the honest answers are `raise=0,1,2,3` (a block) or a woven model —
  never a subset.
* **Look at the tile before authoring a name for it.** Four of the outdoor lines carried a comment
  naming something the picture is not, and each wrong name produced a wrong shape.
* Coverage stayed at 100.0% of the playable world through every one of these bugs. The census
  counts placements, not whether a placement is right, and says so — but it means a number that
  looks finished is worth nothing as evidence about how it looks.
