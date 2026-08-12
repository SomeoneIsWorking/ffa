---
id: 47
title: Map $07 room (1,1) differs from the ROM in exactly 3 cells, and I twice asserted the wrong reason
status: open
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

## Lesson

Two plausible stories in a row, neither checked before being written down, one of them shipped in a
commit message and an instrument record. The measurement that killed both took under a minute:
print the two grids side by side, and read what the routine actually calls.
