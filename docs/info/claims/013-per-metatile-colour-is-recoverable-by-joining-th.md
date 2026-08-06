---
id: C013
kind: claim
status: holds
created: 2026-08-06
tags: colour,dx
depends: tools/extract/metatile_colours.py
---

## Claim

Per-metatile colour is recoverable by joining the room grid, VRAM bank 1 attributes and CGB palette RAM.

## Evidence

On DX map $04 room (4,1) at scroll 0, tools/extract/metatile_colours.py resolved all 15 distinct metatiles to a palette with ZERO conflicts. The result matches the rendered frame: metatile $00 -> palette 0 (20,12,20) purple floor, the wall metatiles -> palette 1 tan/brown, two -> palette 2 blue. The DX patch stores no per-metatile colour; it stores a palette index per 8x8 BG tile in VRAM bank 1, so this join is the only place the mapping exists.

## What would falsify it

metatiles appearing under several palettes in a room (the tool reports that count — a non-zero count means colour is contextual and a single per-metatile colour would be wrong)
