---
id: 47
title: The DX patch RELOCATES room data to banks the base ROM lacks, so DX harvests must not be scored against the base image
status: resolved
symptom: check_harvest_grids.py reports 42 differing cells on map $07 room (1,1). That is a SUM over 15 visits: each visit differs in the same 3 cells — (7,3), (7,4), (8,4), where the ROM has $13 and the game has $02, $01, $04.
tags: map-extract,minimap,gotcha,instruments
created: 2026-08-12
updated: 2026-08-12
---

## The correction first

I wrote, in a commit message and in instrument I014, that map $07 is "the minimap map, composed at
runtime by bank01's loadFixedMinimap, so ROM room data is not what gets displayed". **That is
wrong**, and it was a plausible story I never checked.

The ROM's room (1,1) is a coherent minimap picture and the game reproduces **77 of its 80 cells
exactly**:

```
ROM                                GAME
```

Far from "not what gets displayed", the ROM data is almost exactly what gets displayed. The decoder
is doing well here, and my summary made it look like it was failing.

## The second wrong reason

Having found the 3 cells, I assumed the flashing position marker. Also wrong:
`minimapFlashingMarkerInit` (bank01:$42d1) calls `setObjectMetaspritePointer`. **It is a SPRITE.**
It cannot write `wRoomTiles` at all, so it cannot cause a room-grid difference.

## What is measured

* 15 harvested visits. **14 show exactly the same 3 cells; 1 shows none** (`explore-dx.txt`).
* The 3 form an L against the right edge of the drawn region — plausibly a further map area, but
  that is a guess and is labelled as one.
* Not `setRoomTile` (claim C040), weakly: traced `00:$240f` over a 6000-frame run; it fires 4 times
  and writes `$c398`, i.e. cell (2,7). Ours are `$c375` / `$c37f` / `$c380`. Different cells — but
  that run never entered map $07, so this rules the mechanism out only weakly.

## Open

What writes those three cells. Untested candidates: a script on map $07 entry;
`minimapCopyBlankTiles`; or a progress-gated reveal, which would explain the one visit without
them being an earlier save. Cheap next test: trace `00:$240f` plus any `wRoomTiles` write during a
run that actually opens the minimap.

## Watchpoint attempt (2026-08-12) — a NEGATIVE with its denominator

`--watch $c375 --watch $c37f --watch $c380` (the three cells) over a 12000-frame `--explore` run
from `dx-cave.state`. Every write to all three came from `00:$2452` and `00:$2458`, which the
symbol table places inside `loadRoomMetaTilesRLE.loop_inner` and `.jr_00_2457` — the **ordinary RLE
room loader**, writing whole rooms as the player moves.

**This says nothing about map $07.** The run never entered it; it stayed on map $00 the whole time
(the explorer is confined, issue #41). So the result is "the watchpoint works, reports the writing
PC, and saw only the normal loader on the maps it visited" — not "nothing else writes these cells".
Recorded because a negative from a run that could not have produced a positive is worth exactly its
denominator and no more.

WHAT THE TEST STILL NEEDS: a run that opens the minimap, which is where map $07 room (1,1) comes
from. The archived harvests that contain it (`cave-run.txt`, `frontier-ab.txt`) were made by earlier
sessions; reproducing one needs the minimap opened deliberately, which the explorer does not do.

## LOCALISED (2026-08-12) — it is an RLE decode divergence, not an overlay

The earlier watchpoint run used the wrong save state. `dx.state`'s explorer enters map $07 within
3000 frames (`wMapNumber $00 -> $07 by 00:$26df, DE=$0101` — room (1,1), exactly ours), so this is
fully reproducible and my "needs a run that opens the minimap" was another premise that did not
survive checking.

Watching the three cells during that run catches the write:

```
$c375: $00 -> $02  by 00:$2458  DE=$7f07
$c37f: $00 -> $01  by 00:$2458  DE=$7f11
$c380: $00 -> $04  by 00:$2458  DE=$7f12
```

Those are exactly the game's three values, and `00:$2458` is `loadRoomMetaTilesRLE.jr_00_2457` —
**the ordinary RLE room loader**. So every earlier theory is dead: not a script, not
`setRoomTile`, not a sprite, not runtime minimap composition.

And the source addresses are inside room (1,1)'s OWN stream. The decoder computes `(1,1)` at
`$7ee5` and `(2,1)` at `$7f23`, so `$7f07`/`$7f11`/`$7f12` sit within `$7ee5..$7f22`. **The game and
the decoder are reading the same bytes and disagreeing about them** — the pointer is right and the
expansion is not.

NEXT LEAD, concrete: the run-length. `loadRoomMetaTilesRLE` takes the repeat count from
`wMapTileRLECount` ($2447), which `loadMap` writes from the map header at $2727. The decoder uses
the header's `rle_size` unconditionally. If the minimap load runs with a count left over from
another map — plausible, since the minimap path loads map $07 and then restores — the game's own
expansion consumes source at a different rate and lands three cells differently. Test by watching
`wMapTileRLECount` ($c3f9) across the map $07 load and comparing it to map $07's header value.

### The run-length lead is dead too (same session)

Tested immediately rather than left as a suggestion. `--watch $c3f9` (wMapTileRLECount) across the
map $07 load:

```
$c3f9: $00 -> $04  by 00:$272b   (map $07 loading; header rle_size for $07 IS 4)
$c3f9: $04 -> $03  by 00:$272b   (back to map $00, whose header says 3)
```

The count is correct at the moment of the load. So the game and the decoder read the same stream
with the same run length and still disagree on three cells.

I also re-derived the ROM's expansion against the port and they agree on the arithmetic: with
C = rle_size, `dec C / jr Z` exits the inner loop after rle_size-1 writes and the exit path at
$2457 writes once more and increments DE — rle_size writes and one source byte consumed, which is
what `decode_room_tiles` does. No off-by-one found by reading.

CAVEAT ON MY OWN INFERENCE, because this is the step most likely to be wrong: I assumed the write
seen at DE=$7f07/$7f11/$7f12 belongs to map $07 room (1,1), on the grounds that those addresses
fall inside the stream range the decoder computes for it ($7ee5..$7f22). The watch does not report
which room was loading, and the same run loads many rooms — several other groups of writes to the
same three cells appear with quite different values. Confirming the association needs the room
registers sampled at the write, which the watchpoint does not currently print.

### Caveat RESOLVED, and three more causes eliminated (2026-08-12)

The caveat above named a gap in the instrument, so I closed the gap instead of leaving the
inference hanging: `--watch` now prints `map $XX room (x,y)` on every line, read from
wMapNumber/wRoomX/wRoomY. It confirms the attribution directly rather than by argument:

```
$c375: $00 -> $02  by 00:$2458  map $07 room (1,1)  DE=$7f07
```

So the write really does belong to map $07 room (1,1). Measured now, not assumed.

Which sharpens the puzzle rather than solving it. Replaying the decoder's own expansion cell by
cell shows it reads **exactly the same source addresses the game did** — cell 37 from `$7f07`,
47 from `$7f11`, 48 from `$7f12`. Same stream, same rle_size, same byte positions. And:

* **base ROM** at bank $07 `$7f07` = `$13`, not `$02`.
* **DX image** at the same offset = `$13` too, so it is not a patch edit.
* **no bank at all** in the base image has `$02`/`$01`/`$04` at `$7f07`/`$7f11`/`$7f12` — searched
  all 16.

So `A` at the `$2457` write did not come from `[DE]` in any bank. The remaining shape that fits: on
the RLE path the loop exits at `dec C / jr Z` with `A` still holding a RUN VALUE from an earlier
byte while `DE` has not yet been incremented, so the reported DE is the run's own byte rather than
the source of that cell. Following that through is the next step; it means the reported DE cannot
be read as "the byte this cell came from", which is the assumption the whole comparison above rests
on.

ELIMINATED SO FAR, each by measurement rather than argument: a script (`setRoomTile`), the flashing
marker (a sprite), runtime minimap composition (77 of 80 cells match), a stale run-length
(wMapTileRLECount is correct at the load), a DX patch edit, and a bank mix-up.

## Priority

LOW, and deliberately parked. This is three cells on the MINIMAP — not game terrain, not rendered
by the diorama, and not used by any gate's pass/fail. It is filed so the number in
check_harvest_grids' output has an explanation to point at, not because it blocks anything.

## Lesson

Two plausible stories in a row, neither checked before being written down, one of them shipped in a
commit message and an instrument record. The measurement that killed both took under a minute:
print the two grids side by side, and read what the routine actually calls.


## RESOLVED 2026-08-12 — and the instrument I fixed one commit earlier is what found it

Adding the mapped ROM bank to `--watch` output answered it on the first line:

```
$c375: $00 -> $02  by 00:$2458  map $07 room (1,1)  romb $18  DE=$7f07
```

**Bank `$18`.** The base ROM has sixteen banks, `$00`-`$0f`. Bank `$18` exists only in the
DX-patched image, and `DX bank $18 $7f07/$7f11/$7f12` = `$02/$01/$04` — exactly the three values,
confirmed against the dumped image.

So there was never a decoder bug, a script, an overlay or an RLE discrepancy. **The DX patch
relocates map $07's room stream into a bank the base image does not have, and edits it there**, and
`check_harvest_grids.py` was scoring DX-run harvest rows against the BASE ROM. 14 of the 15 visits
came from DX runs; the 1 that showed no difference was a base run, which is why it matched.

## Fix

`check_harvest_grids.py` takes `--dx-image` and scores a row against the DX image when it does not
match the base, reporting which one it matched. `ffa_rom.Rom` now names the DX image as a SECOND
supported layout (by sha1) rather than relaxing its guard — the "confident nonsense" refusal still
applies to anything else.

```
map $07   1200/1200   (was 1158/1200)
TOTAL    15677/15680  (was 15635/15680)
```

The remaining 3 cells are map $01 room (4,7) cell (9,5) across 3 visits — the long-standing entry
on check-extract's known-divergences list. The corpus is now fully accounted for.

## Why it took six wrong guesses

Every one of them was a story about the GAME (a script, a marker, minimap composition, a stale run
length, a patch edit in place, a bank mix-up) when the fault was in **what I was comparing against**.
The instrument printed the writing PC, the registers and eventually the room — everything except
the one field that made the register meaningful. A pointer into `$4000-$7fff` names a different
byte in every bank, and the tool never said which bank. Adding it cost two lines and ended the
investigation immediately.
