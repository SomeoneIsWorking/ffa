---
id: 55
title: tile_look identifies the floor by RGB, so a palette that collapses two indices mislabels object pixels as floor
status: resolved
symptom: The cave tiles $20/$25/$30/$35, authored raise=0,2,3, appear to raise a FLOOR-coloured index in 224 of their 508 room-instances (44%) — but looking at the pictures, index 2 is part of the rock band in every one of them, and the 44% are rooms whose palette happens to draw index 2 in the same black as index 1.
tags: authoring,palette,instrument
created: 2026-08-12
updated: 2026-08-12
---

## What happened

After the palette derivation was corrected (issue #53) I swept every authored `raise=` for the one
defect that actually matters — a placement standing up pixels that are FLOOR — and got 20 hits, all
four cave tiles across six maps. Before editing anything I looked at the tiles, which is what
stopped a wrong fix.

    caves $20 in map $08 room (5,0):  index 1 rgb(0,0,0) FLOOR   index 2 rgb(0,0,0)
    caves $20 in map $08 room (1,0):  index 1 rgb(131,65,65) FLOOR   index 2 rgb(82,41,41)

Same tile, same pixels: the top half is a rock band, the bottom is floor. In room (1,0) index 2 is
plainly a darker shade OF THE ROCK. In room (5,0) that room's palette draws index 2 as black, which
is also what it draws the floor as. **Index 2 never stops being rock; the palette stops
distinguishing it.**

So the authored `raise=0,2,3` is correct, all 20 hits are false positives, and `shapes.txt` needed
no change.

## The methodological flaw, which is the real finding

`tile_look.ground_colour()` returns an RGB and callers test `colour[index] == ground`. That is an
identity test on the RENDERED colour, not on what the index MEANS, so any palette that maps two
indices to one RGB reports the object index as floor.

**Measured across the whole world: 1749 of 16782 (room, tile) instances — 10.4% — have two of a
tile's indices rendering as the same RGB.** Concentrated in the dark maps, which is where it does
the most damage: $0b 630, $06 293, $0c 231, $05 160, $08 147, $0a 126.

Two consequences worth carrying forward:

* `tile_look`'s "!! N different answers across the rooms that hold it" warning is partly an
  artifact. Its docstring cites caves $30/$25/$35/$14/$03 as tiles whose rooms genuinely disagree;
  for at least $20/$25/$30/$35 the disagreement is palette collapse, not ambiguity about the tile.
* it plausibly explains part of issue #49's 37% agreement between the derived suggestion and the
  hand-authored masks — on 10% of instances the derivation is answering a question about rendered
  colour while the mask answers one about structure.

## What would fix it properly

Judge floor by STRUCTURE, not colour: an index whose pixels coincide with where metatile $00 (the
map's plain ground) puts its own commonest index. That is a bigger change than this sweep needed,
and the sweep's conclusion — no placement edits — does not depend on it.
