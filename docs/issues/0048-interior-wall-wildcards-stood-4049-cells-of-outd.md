---
id: 48
title: Interior-wall wildcards stood 4049 cells of outdoor ground and water up 1.15 units
status: resolved
symptom: The overworld desert renders as a raised sand PLATEAU stepping down onto the grass beside it; lake water and shoreline stand up as walls. Map $00 room (7,1) is 73 cells of metatile $05 and rendered as a raised slab with two odd blocks on it.
tags: hd2d,authoring,shapes,wildcard,dx
created: 2026-08-12
updated: 2026-08-12
---

## Cause

`data/diorama/shapes.txt` opens with a `*` block describing the INTERIOR room shell — `$04` top
wall, `$05` top-right corner, `$10` left wall, `$15`, `$40`, `$45`, `$50`-`$55` — each
`voxel h=1.15 raise=0,1,2,3`.

A `*` line applies to EVERY map. The 16 maps share only five metatile tables (claim C054), and on
the outdoor, outdoor-b and title tilesets those same indices are not walls: `$05` is walkable
desert, `$10` is water, `$40` is a half-tile shore. `ShapeTable::find` takes `(map,tile)` before
`(-1,tile)`, so a per-map line beats a wildcard — but where no per-map line existed, the interior
wall won.

## Extent, measured rather than eyeballed

Classifying every cell of every room against the ROM's own land/water bits: **4049 cells** across
maps `$00 $01 $07 $0e $0f` were standing up while the ROM called them ground or water.

    map $00 $05  walkable  1994 cells   <- the desert
    map $07 $10  walkable  1168
    map $00 $40  half       350
    map $00 $10  water      140
    ... 20 (map, tile) pairs in all

## Why coverage did not catch it

Every one of these cells counted as AUTHORED, because a wildcard is a placement. Coverage answers
'does this cell have a decision recorded', never 'is the decision right'. The census says so in its
own caveat (instrument I017) and this is the case that proves it: map $00 was reported 94.7%
authored with 1994 cells of desert standing up inside that number.

## Fix

20 per-map `flat` lines, one per leaking (map, tile), generated from the ROM's three-way split —
the same rule the map $00 block documents, and the same one used to author the outdoor ground.
Nothing here is a judgement about the art.

## Verified

Map $00 room (7,1) re-rendered: voxel cells 74 -> 1 (the rock formation, which should stand), the
sand lies flat on one plane with the grass, and the PNG differs from the before image. Rendered
from the ROM alone via `--rom-room`, under gpuguard, latch clear, exit 0.

## What this does NOT fix

The scrub patches visible lying flat on the sand are unauthored SOLID tiles defaulting to flat —
part of the 13601 SOLID cells that still need a shape judgement. That is authoring work, not a leak.
