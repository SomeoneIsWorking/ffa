---
id: C039
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py
---

## Claim

The ROM-derived DX palette prediction agrees with what real DX runs actually DREW across ten maps: 4952/4960 cells over 62 harvested room-visits (maps $00 $01 $02 $03 $04 $06 $07 $0d $0e $0f). The 8 disagreements are 2 distinct cells in one room, repeated across four files from the same deterministic run.

## Evidence

tools/extract/dx_attrs.py --harvest-check. A harvest line carries map, room, the 80 metatiles the game loaded and, on CGB, the palette index each cell was DRAWN with — recorded by real runs months apart, so the oracle predates the mechanism being known. The prediction needs no save state: (map, room, metatile) -> palette. Map $0e room (1,0), the town room nobody reached in a DX run this session, scores 80/80. The 2 failing cells are map $07 room (1,1) cells (7,4) and (8,4), drawn 3 and predicted 0 — the same room a separate dump showed captured in wMainGameState $11, a MENU, where the tilemap on screen is not the room's.

## What would falsify it

a disagreement in a room harvested while the game was settled — the two known failures are in a room captured mid-menu, and that explanation dies if a settled capture of map $07 room (1,1) reproduces them. Also falsified if the harvest's per-cell palette turns out to be recorded per metatile quad rather than for the top-left tile, which is the quad this compares.
