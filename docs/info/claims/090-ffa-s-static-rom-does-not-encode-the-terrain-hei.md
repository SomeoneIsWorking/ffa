---
id: C090
kind: claim
status: falsified
created: 2026-08-25
tags: terrain,world,hd2d
falsified_on: 2026-08-26
---

## Claim

FFA's static ROM does not encode the terrain height field, on any channel: (1) metatile attribute words carry no elevation signal (common outdoor words $0400/$0530 appear at every generated level on map $00); (2) the overworld is one connected non-cliff surface, so region-uniform labelling is undefined (2 uniform vs 3 mixed regions incl. the whole map); (3) cliff wall metatiles do not encode drop magnitude (each wall tile's measured cap-minus-low-neighbour spread covers 0-16 quarters, e.g. $51: 0x153, 8x50, 12x37, 4x27); (4) ordinary ground tiles bridge 1-3 level steps unmarked ($00: +-4 quarters x270 but also -8 x27, -1 x25). Cliff runs give wall DIRECTION, never absolute or relative MAGNITUDE.

## Evidence

Measured 2026-08-25 against the AoM-derived map-$00 voxel truth (data/generated/terrain/00-map.terrain, 137,456 voxels): per-attribute-word level histograms, connected-component region analysis, per-wall-metatile drop distributions, and non-cliff bridging distributions. Scripts were ad-hoc session analysis over tools/extract/ffa_rom.py decoders; the numbers above are the denominators.

## What would falsify it

a static ROM table or attribute bit whose value predicts measured terrain level on map $00 better than chance, or two outdoor maps where identical cliff-run patterns provably carry different encoded heights

## FALSIFIED 2026-08-26

The connected facade graph preserves the information the non-cliff flood fill discarded: 5,358
facade cells form 22 directed descent candidates among 15 horizontal components, all reach one
boundary base through 15 selected shortest-path edges, and room (7,4) independently derives the
existing 10/6, 6/4, and 4/5 area/level pairs.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
