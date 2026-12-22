---
id: 187
title: FFA's map cannot be lifted into clean 3D by code alone
status: dead-end
symptom: Lifting FFA's map from its own pictures reproduces FFA under FFA's camera but is a mess of one-cell slabs under the 58° camera.
tags: love,render,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S015
---

## Reproduction

Map $00 rooms (6..8, 3..5). Per room and column, each upright picture (PictureClasses) raised the
level by one going north and each other picture became a top at world row = source row + level.
Under FFA's camera (row = z - y) all 720 cells matched FFA; under the 58° camera the hill east of
spawn was a ragged field of slabs.

## Cause

FFA draws mountains as rock fill (`$41`) with ledges (`$00`) cut in at uneven depths; the rock rows
per column vary with the ledges' diagonal edges, so an exact per-column reading gives each column its
own height. Flattening each ledge region to its median level broke 104 of 720 cells and left holes;
taking each region's level from the AoM-drafted terrain broke 134 and still left holes, because the
drafted levels carry AoM's regional offset.

## Outcome

The shape has to be designed by hand (docs/plans/0188-hand-designed-3d-map.md), with FFA's picture placed on it;
FFA's pictures alone do not determine heights. The prototypes are scratch only.
