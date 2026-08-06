---
id: C014
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py, tests/fixtures/harvest-dx.txt
---

## Claim

The ROM map decoder reproduces rooms captured from a human play session across six maps and both encodings.

## Evidence

20 rooms harvested by playing the DX image (maps $00 $01 $02 $04 $0e $0f; four RLE, two template) decode to 1597/1600 cells — 18 of 20 rooms exact. The comparison is valid because the DX patch does not touch banks 5-7 at all, so room tile streams are unmodified from the base ROM.

## What would falsify it

a harvested room falling below its recorded match count, or the DX patch gaining records in banks 5-7 (which would invalidate comparing DX-loaded rooms against base-ROM decoding)
