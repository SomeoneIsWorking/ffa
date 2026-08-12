---
id: 54
title: Map $0f room (3,0) programmes palette block 234, which is in no table row
status: open
symptom: After a full --goto-script warp to map $0f (3,0), CGB palette RAM matches ROM block 234 exactly, but the bias-$61 palette table holds 46 for that scene and 234 appears nowhere in map $0f's row (max 89). Every other settled room on 13 maps now matches.
tags: dx,palette,re
created: 2026-08-12
updated: 2026-08-12
---

## What is measured

The warp is exonerated first: `--goto-script` reports `map $0f (3,0) after 34 frames, script ended
43 frames later, state now $00`, and `wMapNumber/wRoomX/wRoomY` read $0f/3/0 afterwards. So the
room loaded and the load finished.

    room            table(bias $61)   true block   table scores
    map $0f (3,0)         46             234          5/64
    map $0f (1,0)         43              43         64/64
    map $0f (0,7)          0 (sentinel)   31         64/64 via the sentinel rule
    map $0f (4,5)          0 (sentinel)   31         64/64 via the sentinel rule

So three of the four map-$0f rooms tested are correct and this one is not. It is not a map-wide
fault.

## What is ruled out

* **Not the sentinel rule.** The table holds 46, not 0.
* **Not a stale palette.** The pre-warp palette is block 0; 234 shares only 8 of 64 bytes with it.
* **Not a mid-fade read.** The script ran to `scriptOpCodeEND` and the state is back to $00, the
  same protocol under which 19 other rooms score exactly.
* **Not a second table with the same shape.** A search over the whole image for ONE 16x256 table
  satisfying all seven confirmed truths plus this one returns **0 bases at any alignment**, so no
  single table of that shape explains both this room and the rooms that already work.

## What it could be, untested

234 is outside the value range of every row in the bias-$61 table (map $0f's max is 89), so
whatever supplies it is not that table. Candidates: a script that sets the palette for this
particular scene (the room-overlay mechanism already known to rewrite cells after a load), or a
per-room override list, or the DX patch relocating this map's palette data the way it relocates map
$07's ROOM data to bank $18 (issue #47).

## Why it is worth chasing rather than tolerating

One room out of 1100 is small, but the mechanism it hides may not be — if a script can set a
scene's palette, then any room a script touches is outside the static derivation, and the derivation
currently claims to cover the whole world.
