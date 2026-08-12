---
id: I018
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/comb_check.py

## Validated by

Run against BOTH classes on real renders: caught 2 of 6 known-bad tiles (cliffs $41/$31, by their 35 and 58 holes) and MISSED 4 ($47 $4f $37 $3b all score 1 component / 0 holes). Flagged 3 of 5 believed-fine tiles, of which $16 (a flame) really was bad. The hypothesis is incomplete: there are two defects and this measures only the fragmented-mask one, not the solid-1.15-prism-with-streaked-sides one. An OK is NOT a clean bill of health. --selftest: 6 groups, includes a checkerboard that MUST score COMB and a solid blob that MUST score OK.

## Known failure modes

(none recorded yet)
