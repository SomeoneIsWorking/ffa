---
id: 51
title: 109 rooms resolve to DX palette selector 0 and render white-on-black — unsettled
status: open
symptom: A sweep of 32 rooms across all 16 maps found three (map $09 (4,2) and (4,3), map $0b (7,5)) drawn as white outlines on black, which does not look like a cave.
tags: dx,palette,render,unsettled
created: 2026-08-12
updated: 2026-08-12
---

## What was measured

Every one of the odd-looking rooms resolves to **palette selector 0**; every normal-looking room
in the same maps resolves to 8. The selector comes from bank `$11`'s per-map table, indexed by
`scene_id = (room_x << 4) | room_y` (`dx_attrs.page_from_rom`).

Selector 0 is **not** an out-of-range fallback. `page_from_rom` returns `None` only when the
address leaves the bank window; a 0 is a byte the table really holds. And block 0 is a structured
palette, not blank:

    selector 0   pal0 (0,148,65) (0,0,0) (0,0,0) (255,255,255)      <- green, black, black, white
                 pal1 (0,148,65) (197,115,0) (131,32,0) (32,8,0)    <- green over browns
    selector 8   pal0 (131,131,255) (255,57,131) (123,0,65) (65,0,32)
                 pal1 (172,41,82) (115,115,189) (106,0,57) (49,0,24)

**The denominator.** Over all 1100 rooms of all 16 maps, the selector histogram is
`{8:244, 1:197, 3:180, 10:109, 0:109, 16:52, 4:35, ...}` — **109 rooms, 9.9% of the world**, land
on selector 0, spread across maps `$05`(8) `$06`(15) `$07`(17) `$08`(7) `$09`(2) `$0a`(6)
`$0b`(30) `$0c`(11) `$0f`(13). No room of the two OUTDOOR maps uses it.

## Why it is suspicious and why that is not enough

Selector 0's `pal0` colour 0 is `(0,148,65)`, the overworld's grass green, and its `pal1` is the
overworld's browns — yet the outdoor maps never select it, and the maps that do are caves and
interiors. That reads like a table whose entry-0 is a default the caves are falling into.

Against that: the value is a real table byte, the affected rooms cluster (map `$09` (4,2) and
(4,3) are adjacent), and 30 of map `$0b`'s rooms using one palette is what a themed area looks
like. A stark cave is not impossible.

## What would settle it, and why it was not done here

The oracle is SameBoy's own picture of one of those rooms — `check-extract.sh` compares the
rasteriser against the emulator pixel for pixel. That needs the machine actually IN map `$09`
room (4,2), and there is no save state there and no scripted route to it. Getting one is the
work; nothing short of it is evidence, and guessing at the answer would put a colour hack in
front of an unfinished piece of RE.

**Do not "fix" this by special-casing selector 0.** If the derivation is wrong the bug is in the
index or the bank, and every room using every other selector is then also unproven.

## Related

Claims C036-C038 (the DX room palette derivation) are what this would falsify if the derivation
turns out wrong; they were verified on six scenes and 320/320 room cells across two maps, none of
which was a selector-0 room. That is the gap: the claims are true of what they were tested on and
say nothing about this 9.9%.
