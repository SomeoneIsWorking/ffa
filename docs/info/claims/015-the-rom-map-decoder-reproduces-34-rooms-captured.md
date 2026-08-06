---
id: C015
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py, tests/fixtures/harvest-dx.txt
---

## Claim

The ROM map decoder reproduces 34 rooms captured from human play across seven maps and both encodings, at 99.89%.

## Evidence

34 distinct rooms harvested by playing the DX image (maps $00 $01 $02 $04 $0d $0e $0f; 29 RLE, 5 template, including the first cave room at 80/80) decode to 2717/2720 cells, 32 of 34 rooms exact. The two imperfect rooms are the two long-known ones: map $01 (4,7) cell (9,5), unexplained since the divergence list was created, and map $04 (4,0)'s south door. Valid because the DX patch has no records in banks 05-07 where room streams live.

## What would falsify it

a harvested room decoding below its recorded score, or the DX patch gaining records in banks 05-07
