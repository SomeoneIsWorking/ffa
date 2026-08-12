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
