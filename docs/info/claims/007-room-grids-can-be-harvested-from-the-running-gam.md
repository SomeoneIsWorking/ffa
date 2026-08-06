---
id: C007
kind: claim
status: holds
created: 2026-08-06
tags: extraction,tooling
depends: src/main.cpp, tools/extract/ffa_rom.py
---

## Claim

Room grids can be harvested from the running game automatically, and every RLE room so harvested matches the ROM decoder exactly.

## Evidence

ffa --load-state ... --wander --harvest over 120k frames collected 8 distinct rooms across maps $00, $03, $07, $0e. All 7 RLE rooms matched the ROM decode 80/80; the template room was refused. Includes map $0e, which no hand-made fixture covered.

## What would falsify it

a harvested RLE room matching at less than 80/80, or the harvest returning fewer rooms than maps visited (which would mean the stability filter is dropping real rooms)
