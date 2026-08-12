---
id: I014
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

check_harvest_grids.py — the ROM room decoder against the grids the game itself loaded

## Validated by

Run against BOTH classes. POSITIVE: 15629/15680 cells over 196 room-visits, 52 distinct rooms, 10 maps, and every one of the 51 differences is already-known and explainable — 42 are map $07 room (1,1) — CORRECTED 2026-08-12, see issue #47: that is a SUM over 15 visits of the SAME 3 cells, and the ROM room is reproduced by the game in 77 of 80 cells. My original note here said the minimap is composed at runtime so ROM room data is not what is displayed; that is wrong and was never checked. The cause of the 3 cells is NOT the flashing marker either (minimapFlashingMarkerInit calls setObjectMetaspritePointer — it is a sprite and cannot write wRoomTiles) and is currently UNKNOWN, 3 are map $01 room (4,7) which is on check-extract's known-divergences list, and 6 are the issue #43 south-door pair on maps $04/$06. NEGATIVE: the --selftest asserts a ONE-CELL difference is detected (so the comparison can fail), a missing corpus directory yields nothing rather than a clean pass over zero rooms, and a malformed harvest line is COUNTED as skipped rather than silently dropped; the run prints that skipped count (0 today) beside the totals. It also refuses with exit 1 rather than passing if the corpus produces zero comparable rooms. STRUCTURAL BLIND SPOTS, printed on every run: it compares metatile INDICES not pixels (that is check-extract.sh, denominator still two rooms); it only covers rooms real sessions reached, so per-map denominators are printed and a map with 2 visits is not a verified map; and a divergence can be a runtime script edit (claim C040) rather than a decoder fault, so it is advisory in the gate and does not fail it.

## Known failure modes

(none recorded yet)
