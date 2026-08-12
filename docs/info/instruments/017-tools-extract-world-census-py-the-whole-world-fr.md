---
id: I017
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/world_census.py — the whole world from the ROM alone (maps, rooms, cells, metatile census, authoring worklist), no emulator or harvest

## Validated by

Validated against BOTH classes before being trusted. --selftest exercises the shipping rules, not copies: the authoring match in all four directions (a tile authored for its own map, the SAME tile on a different map which must NOT count, a `*` wildcard which must count on an arbitrary map, and a MISSING shapes.txt which must not report anything authored); the worklist ordering, where an authored 400-cell tile must be absent and a 50+20-cell tile must outrank it, so a list in encounter order rather than impact order fails; cross-map cell summing; the share denominator, including that an empty placement table reports 0/476 and never 0/0; and that a failed room stays counted against the room total instead of vanishing. 9/9 groups pass. REFUSALS are real and exit 2, verified by running them: no ROM given, a ROM path that does not exist ('this searched NOTHING'), an unrecognised sha1, and a sweep that decodes no map at all. A room that will not decode is recorded with its reason and printed, never skipped, because a census that drops what it cannot read reports a smaller world as a complete one. POSITIVE CASE ON REAL DATA: 16 maps, 1100 rooms, 1100 decoded, 0 failed, 88000 cells (claim C053), cross-checked for inflation (0 all-$00 rooms, 0 null tile pointers, 31 uniform). CAVEAT, and it is the one to know: this reports metatile INDICES and authoring COVERAGE, not pixels. It cannot tell you whether a placement looks right — moving a cell from unauthored to authored can change zero pixels, because unauthored cells already lie flat by default. Proved that on purpose: adding `* $00 flat` took map $0b room (2,2) from 22/80 to 70/80 authored and produced a BYTE-IDENTICAL PNG. Use --diorama for the picture; this tool answers 'what is the world and what has a decision recorded', never 'does it look right'.

## Known failure modes

(none recorded yet)
