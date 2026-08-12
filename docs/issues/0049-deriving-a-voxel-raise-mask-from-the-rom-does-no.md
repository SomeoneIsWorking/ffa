---
id: 49
title: Deriving a voxel raise= mask from the ROM does not work — it is a judgement, twice measured
status: dead-end
symptom: Authoring the remaining ~265 SOLID metatiles needs a raise= mask per tile, which is slow. Two attempts to derive it automatically both disagree with the existing hand-authored masks.
tags: hd2d,authoring,shapes,dead-end,voxel
created: 2026-08-12
updated: 2026-08-12
---

## What was tried

`raise=` names which of a metatile's four colour indices ARE the object and which are the floor
it stands on. The map $03 block states the principle it used: *'Furniture raises 1,2,3 and leaves 0
flat, so each object stands on the floor tile it is drawn over.'* That sounds derivable — the floor
shades are the ones matching the room's ground colour — so it was derived and SCORED against the
118 hand-authored masks that already exist.

    attempt 1  floor = the top TWO colours of metatile $00, tested per pixel   28% agreement
    attempt 2  floor = the single dominant colour, an index is floor only
               if EVERY pixel of it is exactly that colour                      37% agreement

## Why it fails

The mismatches are not noise, they are systematic. Map $00 tiles $31, $41 and $5b are all
authored `raise=1,2,3` while the derivation says `0,1,2`. The human convention is about the
INDEX — 'index 0 is the lightest, leave it flat' — and not about matching a colour. Where a tile's
palette slot puts the light shade somewhere other than index 0, the two rules part company.

## What is true and still useful

Reading a tile as a 16x16 picture with the palette of a room that CONTAINS it, printed beside that
map's ground colour, makes the call quick and reliable by eye. It also catches the case that would
otherwise be assumed: on caves $4f the ground is index **1**, not 0, so the mask is `0,2,3`.

The derivation happens to give the right answer for the six tiles authored that way on 2026-08-12
— but those six were read by eye first, so that agreement is not evidence about the other 259.

## Do not

Bulk-apply `raise=0,1,2,3` because it is 54 of 64 existing lines. It is a majority, not a rule; the
other 10 leave the floor flat, and applying the majority would put a solid block of bush-plus-grass
where a bush on grass belongs, in ~16% of cases, indistinguishable in the file from an authored
decision.

### Note (2026-08-12)
THIRD SHORTCUT TRIED AND FAILED, 2026-08-12 — a shape discriminator, not a colour one.

Idea: an OBJECT on a walkable tile should be one compact blob of non-ground pixels, while a
SURFACE (grass, paving, ripples) should be dispersed texture. Measured as the largest 4-connected
run of non-ground pixels, as a percentage of the cell, and CALIBRATED AGAINST BOTH CLASSES BEFORE
USE — which is the only reason it did not get used:

    known OBJECTS (authored to stand)      indoor $0d 62%   caves $44 81%
    known SURFACES (authored flat)         outdoor $24 13%  town $18 42%
                                           outdoor $0b 84%  town $7f 86%

It is wrong in both directions. 'Leafy ground' scores higher than either object. Dense foliage is
one connected blob covering most of the cell and is still a surface you walk on.

So all three shortcuts are dead: floor-colour matching (28%), the stricter per-index version (37%),
and now shape compactness. What distinguishes a walkable object from a walkable surface is what the
picture DEPICTS, and nothing measurable stands in for it. The remaining ~65 clean walkable tiles
need eyes, roughly six per pass with tools/extract/tile_look.py.


## Partial explanation found 2026-08-12 (issue #55)

The derivation and the hand-authored masks are not always answering the same question. The
derivation asks "is this index drawn in the ground COLOUR", by RGB equality; the mask says "is this
index part of the OBJECT". A palette that draws two of a tile's indices in the same RGB makes those
two questions disagree, and **10.4% of the world's (room, tile) instances — 1749 of 16782 — have
such a collapse**, concentrated in exactly the dark maps where authoring is hardest.

Worked example: caves `$20` index 2 is a darker shade of its rock band. Map `$08` room (1,0) draws
it `(82,41,41)` against a `(131,65,65)` floor and the derivation gets it right; room (5,0) draws
both index 2 and the floor pure black and the derivation calls the rock floor. 44% of that tile's
508 room-instances fall the wrong way, with the tile identical throughout.

So some part of the missing 63% is this, not a defect in the masks. It does NOT make the derivation
usable — the fix is to judge floor by structure rather than colour, which is unbuilt — but "37%
agreement" overstates how wrong the derivation is about what it is actually asked.