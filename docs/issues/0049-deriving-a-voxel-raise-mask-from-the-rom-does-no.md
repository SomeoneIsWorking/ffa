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
