---
id: I018
kind: instrument
status: retired
created: 2026-08-12
---

## Instrument

tools/extract/comb_check.py

## Validated by

Run against BOTH classes on real renders: caught 2 of 6 known-bad tiles (cliffs $41/$31, by their 35 and 58 holes) and MISSED 4 ($47 $4f $37 $3b all score 1 component / 0 holes). Flagged 3 of 5 believed-fine tiles, of which $16 (a flame) really was bad. The hypothesis is incomplete: there are two defects and this measures only the fragmented-mask one, not the solid-1.15-prism-with-streaked-sides one. An OK is NOT a clean bill of health. --selftest: 6 groups, includes a checkerboard that MUST score COMB and a solid blob that MUST score OK.

## Known failure modes

Retired 2026-08-20 with the procedural `raise=` extrusion mechanism it measured. The executable
was removed rather than retained as a path back to generated geometry. This record remains only as
historical evidence for why palette-index masks were rejected.

## Later measurements (same session)

**Missed the biggest one.** Outdoor `$7f` is 157 cells of CONIFER still authored as a 1.15-cell
prism, and it scores OK — one component, no holes. It was found by ranking on CELLS, not on score.
`--by-cells` now exists and is the right way to read the output; the score is a hint, the cell
count is the cost.

**Two false-positive classes confirmed by rendering, not by argument:** door jambs (indoor `$03`
`$14` `$20` `$25` `$30` `$35`) and fences/railings (indoor `$2a`, 256 cells, the largest subset
remaining). Both are objects the game draws WITH daylight through them, which the score cannot
distinguish from daylight punched through something that should be solid.

Net after working the list: the sweep went 67 -> 51 COMB, and the two genuine finds were the caves'
dither pair `$03`/`$14` and the overworld scrub `$3d`/`$3e`. Every other real defect fixed this
session was found by looking at a render.
