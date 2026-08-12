---
id: 43
title: A templated room entered by SCROLLING keeps its template metatiles, because the door you walked through is left open
status: resolved
symptom: map $04 room (4,0) and map $06 room (3,1) decode to $42/$43 at cells (4,7) and (5,7) where the harvested game shows $52/$53. Originally mis-titled as 'a door byte the game updates at RUNTIME, so a static decode cannot produce the open-door cells' — the door byte is static; the ENTRY DIRECTION is the runtime input, and it is a parameter, not an obstacle.
tags: rooms,re,room-overlays
created: 2026-08-12
updated: 2026-08-12
---

## What the static data says

Both maps are encoding 1, so the templated door pass in the decoder DID run for these rooms.
Dumping their door-value tables (room_addr + 6, 16 entries of two bytes, indexed by
`((door & 3) * 4 + slot) * 2`):

    idx  6  $52 $53   (door&3=0, slot=3)      <- what the GAME shows at (4,7),(5,7)
    idx 14  $42 $43   (door&3=1, slot=3)      <- what the DECODER produces
    idx 22  $51 $54   (door&3=2, slot=3)

identical in both maps for every entry up to idx 22. The static door bytes at `room_data`:

    map $04 room (4,0):  $00 $02 $02 $01
    map $06 room (3,1):  $02 $02 $02 $01

## Why "the decoder indexes the door bytes backwards" is NOT the answer

That was the first hypothesis and it fits map $04 exactly: pairing slot 3 with door byte index 0
gives `door=$00` -> idx 6 -> `first=$52 second=$53`, and the pass writes
`grid[74]=first, grid[75]=second` — i.e. (4,7)=$52 and (5,7)=$53, matching the game cell for cell.

It fails on map $06. There door byte index 0 is $02, which gives idx 22 -> $51/$54, and the game
shows $52/$53 there too.

## What that leaves

TWO maps with DIFFERENT static door bytes produce the SAME observed cells, and those cells are the
`door&3 == 0` entry. A value that does not vary with the static input is not coming from the static
input. The likely reading is that the door byte is RUNTIME state — the game recomputes it from
whether the door is currently open (both harvests were recorded by a player who had just walked in
through that door) and calls the same table lookup.

STATUS: this is inference from two samples, not a traced mechanism. It is recorded because the
first hypothesis was wrong in a way that looked right on one map, and the next session should not
re-derive it.

## The measurement that would settle it

Reach map $04 room (4,0) or map $06 room (3,1) with a live run and watch `$c39a`/`$c39b` (cells 74
and 75). If the writer is `setRoomTile` the mechanism is the script (claim C040) and this note is
wrong; if it is the templated door pass, read the door byte it actually used out of the registers.
Neither room is reachable from any save state currently in scratch/saves, which is why this stops
here.

## Also unresolved: the slot/cells pairing

`decode_room_tiles`' door loop pairs `slot = 4 - counter` with `doorMetatileLocation[counter - 1]`,
i.e. slot 0 with the SOUTH pair and slot 3 with the NORTH pair. Both samples here exercise only
slot 3 / south, so they cannot distinguish that pairing from its reverse. Do not "fix" it on the
strength of this note.


## RESOLVED 2026-08-12 — by reading, not by playing

This was recorded as blocked on "a save state made by playing", because the hypothesis needed the
same room entered by warping vs scrolling. The hypothesis was right and the premise was wrong: it
is decidable statically.

`loadRoomMetaTilesTemplated` (bank00:`$255d`) passes A through `objectReverseDirection` (`$29e4`:
swap bits 0/1, swap bits 2/3) into C, and the door loop does:

```
.loadDoorTilesLoop:
    ld   A, [HL+]        ; the door byte
    bit  7, A
    jr   NZ, .jr_00_25a9 ; bit 7 set -> open
    srl  C
    jr   C, .jr_00_25ab  ; <-- THIS. Bit shifted out set -> door OPEN, value table SKIPPED
```

When a door is marked open the value table is never consulted, so **the template's own metatiles
stand**. And the two callers differ exactly there:

* `$2778` — the `loadMap` path — does `ld A,$00`. No door is open.
* `$26b9` — the room-change path — does `ld A,C`, a live direction.

## The test that needed no save state

If the south door was left open, then the bare template must ALREADY hold the values the game
showed. It does, on both rooms:

```
map $04 room (4,0) cell (4,7):  template $52   door-value pass $42   game $52
map $04 room (4,0) cell (5,7):  template $53   door-value pass $43   game $53
map $06 room (3,1) cell (4,7):  template $52   door-value pass $42   game $52
map $06 room (3,1) cell (5,7):  template $53   door-value pass $43   game $53
```

Sweeping `entry_dir` 0..15 through the ported decoder reproduces the game's grid for every
direction with bit 2 (north) set and only those — which reverses to bit 3, south, the side walked
in from. Both rooms land on the same answer independently.

## So it was never a decoder fault

Both answers are correct to different questions. `entry_dir` is now a parameter of
`decode_template_room`, defaulting to 0 (the `loadMap` path, which is what a static extractor
describes). `check_harvest_grids.py` scores template maps **2080/2080** and reports these two as
explained-by-entry-direction rather than as divergences. Claim C047.

## What is still inferred

The direction is deduced from the grid matching, not observed — no trace confirms C at `$26b9` for
those visits, and every bit-2 direction gives the same grid, so the evidence pins the AXIS rather
than the exact bitmask. Recorded in C047's falsifier.

## Lesson

"Blocked on a save state" was a statement about the experiment I had imagined, not about the
question. The mechanism was four instructions and a register, and the prediction it made was
checkable against data already on disk.
