---
id: I015
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

ffa --watch <sym|$hex> — write watchpoint, now with room context

## Validated by

EXTENDED 2026-08-12 to print 'map $XX room (x,y)' on every line, from wMapNumber/wRoomX/wRoomY. WHY: on issue #47 the watchpoint reported the writing PC and the registers but not WHICH ROOM was loading, so a write caught during a room load could only be attributed by guessing — I inferred the room from DE falling inside its computed stream range and wrote the guess into an issue with a caveat. With the field added, the same run confirms it directly: '$c375: $00 -> $02 by 00:$2458 map $07 room (1,1) DE=$7f07'. VALIDATED AGAINST BOTH CLASSES in one run: the same watched address reports map $00 rooms (11,9), (7,4), (7,5), (6,5) and map $07 room (1,1) on different writes, so the field tracks the load rather than printing a constant. The three peeks are of fixed WRAM addresses written by loadMap at bank00:$26dc/$273b/$273f, so they are valid whenever the game has loaded a map at all — during boot, before the first load, they read whatever WRAM holds and the line should not be trusted for attribution.

## Known failure modes

(none recorded yet)

## Fixed 2026-08-12 — it capped on the wrong axis and so could not answer its own question

`--watch` printed the first `--trace-limit` changes and nothing after, while `--trace` beside it
already capped by NOVELTY. On issue #54 that meant **8 lines shown out of 4025 value changes**, all
eight from the same generic uploader, and the one caller that mattered was invisible. A watch exists
to answer "WHO changed this byte", so the axis novelty has to be measured on is the WRITER.

Now: the first `--trace-limit` changes print, **plus every change from a bank:PC not seen before**,
however late it appears — and the summary line lists **every** distinct writer with its count,
uncapped, sorted by count. The same run went from "8 shown" to "16 shown, 9 distinct writer(s)" and
immediately named `bank $10:$40bc-$40ca` as the palette uploader, which is what narrowed #54.

Proof it can show the other answer: the writers list on that run is
`00:$082a x1640  10:$40be x378  10:$40c0 x378  10:$40bc x377  10:$40c4 x282 …` — a rare writer and a
hammering one are told apart rather than one hiding the other. The per-change lines are still capped
(they have to be, at 4025 changes); the writers list is not, because a partial answer to "who" reads
as a complete one.
