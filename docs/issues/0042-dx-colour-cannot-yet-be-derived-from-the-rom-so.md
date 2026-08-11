---
id: 42
title: DX colour cannot yet be derived from the ROM, so a room must be VISITED to render it
status: investigating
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
