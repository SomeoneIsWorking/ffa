---
id: 43
title: The templated door pass reads a door byte the game updates at RUNTIME, so a static decode cannot produce the open-door cells
status: investigating
symptom: map $04 room (4,0) and map $06 room (3,1) both decode cells (4,7),(5,7) as $42/$43 while the running game shows $52/$53 — the same observed values from two maps whose STATIC door bytes differ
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
