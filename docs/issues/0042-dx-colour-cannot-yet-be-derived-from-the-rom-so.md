---
id: 42
title: DX colour cannot yet be derived from the ROM, so a room must be VISITED to render it
status: resolved
symptom: the diorama takes per-cell CGB palette from the live BG tilemap, so rendering map $0e in DX colour needs a save state standing in it — and no autonomous route reaches it
tags: dx,re,hd2d,palettes
created: 2026-08-12
updated: 2026-08-12
---

## Why this is the real blocker

`--diorama` reads the LIVE BG tilemap for artwork, palette, VRAM bank and flips (claim C020). That
is correct — it is what the game draws — but it makes "render map $0e in colour" depend on standing
in map $0e, which turned into an open-ended search with an autonomous explorer. The port should
derive it, not visit it.

## What the DX patch actually does — first reading, PARTIAL

The base ROM is DMG-only and has no CGB attributes at all, so this code is ADDED by the patch and
has no listing. `--watch $9c22` names the writer, now that traces print bank:PC:

    [watch] $9c22: $00 -> $f9  by 12:$4095
    [watch] $9c22: $f9 -> $07  by 12:$40be

Ghidra on DX bank $12 (`FFA_BANK=12 FFA_IMAGE=dx ./scripts/ghidra-decomp.sh 4040`) gives the
attribute writer as roughly:

```
if ((H < 0x9c) || (D != 0x7f)) {
    t    = [$DA00 + A]                      // A is the tile index being written
    attr = [ (([$DC00] + 0x41) << 8) | t ]  // a ROM page selected by $DC00
    if (attr > 7) { attr = <call to $7e00> }
} else {
    attr = 7                                // the $9C00 map's default
}
while (ff41 & 2) ;                          // wait for VRAM
*HL = attr
ff4f = 0xfe                                 // VBK back to 0
```

So the shape is: a per-tile colour CLASS in WRAM at $DA00, and a ROM table page chosen by a
per-room selector at $DC00. If that holds, the port can compute a room's attributes from the ROM
plus those two, and needs no visit.

## NOT CONFIRMED — and the first attempt to confirm it failed for two knowable reasons

Reading a live dx.state: `[$DC00] = $05`, but `[$DA00..$DA0f]` came back all zero and every
attribute I compared was $07. Both are explained by my own sampling, not by the mechanism:

1. I compared the **$9C00** map, which is the WINDOW. The decompile's own `else` branch says that
   map is a flat 7, so "all attrs are 7" is what a correct reading of the wrong map looks like.
   The BG is at $9800 when LCDC bit 3 is clear.
2. $DA00 and $DC00 are in the **switchable** $D000-$DFFF WRAM bank and I assumed SVBK bank 1
   without checking. All-zero is what reading the wrong bank looks like.

So this records a HYPOTHESIS with the code it came from, not a result. Next: read SVBK, dump the
right WRAM bank, compare against the $9800 map, and only then write it up as a claim.

## Tooling this needed, and now has

- `--dump-image <path>` — the image the machine will RUN, base or DX-patched. Game content; goes
  under scratch/.
- `ghidra-decomp.sh` takes `FFA_BANK` and `FFA_IMAGE`, one Ghidra program per (image, bank), each
  imported at the address its bank is MAPPED at. It says plainly that a non-base-bank-0 target has
  no symbols applied, so no name in that output is mistaken for the disassembly's.
- traces and watches print `bank:PC`.

### Note (2026-08-12)
CONFIRMED, and the hypothesis above was right about the shape and wrong about nothing important.

    attr(cell) = image[bank $12][ ((([$DC00] + $41) << 8) | [$DA00 + tile(cell)]) - $4000 ]

Claim C034, instrument I009 (tools/extract/dx_attrs.py, --selftest).

How each part was pinned rather than assumed:

  the bank    of the image's 64 banks, exactly ONE ($12) satisfies all 42 (tile,attr) pairs of
              the first scene. Not read off the writer's own bank and hoped for.
  per tile    inside the ROOM, tile -> attr has ZERO conflicts over 42 distinct tiles in 320
              cells. Over the whole 32x32 map it has 288 conflicts — all of them outside the
              room, where the same routine's other branch fixes the attribute at 7. That is why
              the earlier "all attrs are 7" reading was mine and not the game's.
  not per     a flat metatile-indexed byte table was searched for across all 1048320 candidate
  metatile    offsets of the image: found NOWHERE. Metatile -> attr does happen to be conflict
              free within one room (14 distinct metatiles, 75 of 80 cells with a uniform 2x2),
              which is exactly the kind of coincidence that would have become a wrong claim
              without the search.
  two scenes  dx.state room (10,9) scroll (0,0), [$DC00]=$05 page $46 -> 320/320; room (6,5)
              scroll (136,128), [$DC00]=$01 page $42 -> 320/320. Different selector, different
              page, same formula.

WHAT IS STILL MISSING FOR "RENDER A ROOM WITHOUT VISITING IT". $DA00 and $DC00 are WRAM, filled by
the room loader, so this moves the dependency from "the tilemap the PPU drew" to "two tables the
loader filled" — one step, not the whole way. The next RE step is where the loader gets them from:
if [$DC00] is a function of (map, room) and $DA00 of the map's tileset, both come out of the ROM
and the visit requirement is gone. `--watch $dc00` on a room transition is the measurement.

### Note (2026-08-12)
The scene id is the room number in hex (claim C036), so the page chain is entirely ROM data. What
is left is $DA00, and two searches say it is BUILT rather than stored:

  - its 256 live bytes appear NOWHERE in the 1 MiB image, on all three scenes;
  - restricted to the 42 VRAM slots map $00's room actually uses, no offset in the image
    reproduces them either.

The second search on the map $07 dump is worthless and the tool said so: that dump has only ONE
used slot, so seven offsets "matched". Recording that because a one-slot denominator is exactly
the shape of evidence that reads as a result.

Bank $13 at $4009 does `[$DA00 + vram_slot] = class`, indexed by WHERE a tile landed in VRAM
rather than by which tile it is, which is why no flat slot-indexed table exists. Deriving it means
modelling the tile loader's source-to-slot mapping. Next measurement: trace bank $13:$4009,
recording (slot, class) together with the loader's source pointer from the registers, and check
the class against a per-tileset table beside the graphics in ROM.

Tracked from here as re-frontier step `dx-attributes`.

### Note (2026-08-12)
$DA00 is allocated PER ROOM, not per map, so it cannot be extracted once per tileset.

Measured across three dumps: two rooms of map $00 differ in 83 of 256 entries; map $00 vs map $07
differ in 87. (Some of that is stale entries for slots the room does not use, but the used slots
differ too — the two map $00 rooms use different tiles.)

With --trace bank-qualified, the writer in DX bank $13 at $4009 is isolated and shows the shape:

    #1  A=$aa C=$a6  HL=$daaa  D=0 E=$14
    #2  A=$ab C=$a7  HL=$daab  D=0 E=$14
    #3  A=$ac C=$a8  HL=$daac  D=1 E=$14
    #4  A=$ad C=$a9  HL=$daad  D=1 E=$14

`[$DA00 + A] = C`, A being the VRAM tile slot and C a class id, walked in groups that line up with
a metatile's four tiles while D counts up. So the DX patch records a class as each tile is uploaded
and the VRAM slot is whatever the loader happened to assign.

CONSEQUENCE FOR THE PORT: deriving $DA00 needs the tile loader modelled — which tiles a room
uploads and to which slots — not a table lookup. That is `gfx-extract` / `room-overlays` territory
rather than a DX-patch question, and it is the honest boundary of the dx-attributes step.

### Note (2026-08-12)
$DA00 IS NOT NEEDED. The class it stores is the tile's index in the ROM's own metatile table —
measured 320/320 on a settled scene — so $DA00 is just the loader's record of which source tile
landed in which VRAM slot, and a caller that already has the source index skips the slot entirely.

    attr(quad) = image[bank $12][ ((page + $41) << 8 | metatile.tiles[quad]) - $4000 ]
    page       = image[bank $11][ (((map & $7f) + $41) << 8 | (roomX << 4 | roomY)) - $4000 ]

`dx_attrs.py --rom-only` predicts a room's whole attribute map from (map, roomX, roomY) plus the
metatile grid, with no VRAM tilemap and no WRAM tables: 1920/1920 cells over six settled scenes.

WHY THE EARLIER MEASUREMENT SAID "BUILT, NOT COPIED" AND WAS STILL RIGHT. $DA00 really is built
per room and really does appear nowhere in the image. The mistake was assuming the port had to
reproduce it. It does not — it has the source index on the other side of the loader's relocation.
Confirming that took noticing the relocation: the ROM's tile index $42 sits in VRAM slot $80 in
one room, a constant offset that varies per load, which is exactly what $DA00 undoes.

A CONTROL THAT DID NOT DISCRIMINATE, recorded because the score looked like a pass. Forcing the
wrong room coordinate still gave 320/320: pages $42 and $4a are byte-identical over the 27 tiles
that room uses. Pages differ from each other in 94-213 of 256 bytes in general, so this is a
property of the room's tile set, not of the mechanism — but it means a 320/320 does not by itself
prove the page selection. The discriminating control is a page that differs on the tiles in use
($46 against that room: 184/320).

REMAINING: all six settled scenes are map $00, and nothing is wired into the renderer yet.
Tracked in re-frontier step dx-attributes.

### Resolution (2026-08-12)
RESOLVED for extraction. A room's DX colour — palette indices AND the RGB behind them — comes out
of the ROM from (map, roomX, roomY) with no save state and no visit:

    sel        = image[bank $11][ (((map & $7f) + $41) << 8 | (roomX << 4 | roomY)) - $4000 ]
    rgb        = image[bank $10][ $4100 + sel * $40 ... +64 ]
    attr(quad) = image[bank $12][ ((sel + $41) << 8 | metatile.tiles[quad]) - $4000 ]

`tools/extract/dump_room.py --dx-image` draws any room of any map in DX colour. The town (map $0e)
renders without anything ever having walked there in a DX run — which is what this issue was
opened about.

Checked against what real runs DREW: 4952/4960 cells over 62 harvested room-visits across ten
maps ($00 $01 $02 $03 $04 $06 $07 $0d $0e $0f), including map $0e room (1,0) at 80/80. The
harvests were recorded months before the mechanism was known, so the oracle is independent.

The 8 failures are 2 distinct cells in one room repeated across four files of one deterministic
run: map $07 room (1,1) cells (7,4) and (8,4). That room was captured in wMainGameState $11, a
menu, where the tilemap on screen is not the room's — the explanation is consistent but NOT
proven, and claim C039 carries it as the falsifier.

STILL OPEN elsewhere: the 3D diorama reads the live tilemap. Wiring this lookup into
src/main.cpp's build_scene is tracked on re-frontier step dx-attributes, not here.
