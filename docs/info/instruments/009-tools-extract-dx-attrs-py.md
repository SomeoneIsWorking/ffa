---
id: I009
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/dx_attrs.py

## Validated by

Run against BOTH classes, three ways. POSITIVE: two live scenes with different page selectors both score 320/320. NEGATIVE (synthetic, in --selftest): one cell's attribute flipped is reported as exactly one miss, so an agreeing-only comparator is ruled out. NEGATIVE (live): forcing the wrong WRAM bank with --svbk 3 scores 0/320 and names the tile, proving the WRAM bank choice is load-bearing rather than incidental. Refuses with exit 2 and 'COMPARED NOTHING' when any of --image/--vram/--wram is missing, and refuses a VRAM dump under 16 KiB because bank 1 is where the attributes are. Denominator is the ROOM's 320 cells only, stated in the docstring: the window/HUD is drawn by the same routine's other branch at a fixed 7, and including it would mix two mechanisms.

## Known failure modes

(none recorded yet)
