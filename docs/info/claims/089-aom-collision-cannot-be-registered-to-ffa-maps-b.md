---
id: C089
kind: claim
status: holds
created: 2026-08-25
tags: hd2d,terrain,world
---

## Claim

AoM collision cannot be registered to FFA maps beyond the overworld by room naming: sk1.mpk holds per-map scol meshes whose non-overworld layouts are sparse larger meshes (M0001 11 files spanning ~50x40 cells at negative offsets; M0002 9; M0003 14) that do not correspond to FFA's per-room grids (map $01 is 8x8 rooms). The overworld M0000 16x16 naming is the only evidenced alignment.

## Evidence

Measured 2026-08-25: rasterizing all M0001 elevated floor triangles (6075 in 11 scol files) and searching translations -100..100 x -80..80 against FFA map $01's 1076 cliff cells scores best IoU 0.086 (101/197 cells) at offset (36,-8) — chance territory. M0000's 256 scol files span exactly 160x128 cells = FFA map $00.

## What would falsify it

an evidenced spatial registration of an AoM non-overworld map to an FFA map (e.g. IoU > 0.5 over a full cliff footprint after translation, or AoM source naming that names FFA rooms)
