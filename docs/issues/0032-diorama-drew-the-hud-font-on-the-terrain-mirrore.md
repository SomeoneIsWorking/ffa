---
id: 32
title: Diorama drew the HUD font on the terrain, mirrored, with scrambled characters
status: resolved
symptom: The 3D room showed text glyphs ("E", "B", "9") as terrain, the scene was vertically mirrored against the game, and 8x16 characters were assembled from the wrong lower tile
tags: render,vram,sprites,colour
created: 2026-08-06
updated: 2026-08-06
---

Four independent bugs, all in the diorama's inputs, found by dumping guest VRAM/WRAM/OAM at a
save state and comparing against the game's own frame for the same instant.

## 1. ROM metatile tile numbers are not VRAM slots

`build_scene` built the BG atlas as "VRAM tile n lives at offset n*16" and indexed it with the tile
numbers from the ROM metatile table. Those are indices into a per-map graphics set; the game copies
only the tiles a room needs into VRAM through a **first-use allocator** starting at slot $80.

Measured on map $0d room (0,5): ROM metatile $00 has tiles 1b 1c 1d 1e, the tilemap draws it with
93 94 95 96 (+$78); metatile $2c is bc bd be bf drawn as a2 a3 a4 a5 (+$e6); $5b is f6 f7 f8 f9
drawn as 97 98 99 9a (+$a1). No constant offset — the VRAM slots are handed out in order of first
use, so the ROM number cannot be resolved statically.

Fix: take the art from the **live BG tilemap**, which holds the resolved slot plus the CGB
attribute byte (palette, VRAM bank, X/Y flip). The ROM metatile table is still what decides SHAPE.

## 2. `$8800` addressing and VRAM bank 1 were ignored

LCDC was $e7, so bit 4 = 0: BG tiles are addressed signed from $9000. Reading slot n from offset
n*16 only agrees in $8000 mode. On a CGB the attribute's bit 3 also selects the tile's VRAM bank.
The atlas now covers both banks (128x256, 256 slots each) and resolves the addressing mode.

## 3. The projection negated clip-space Y

`mat_perspective` set `out[5] = -t` "for Vulkan's Y-down NDC". The whole scene rendered vertically
mirrored. This is nearly invisible in a symmetric room — it reads as a plausible diorama lit from
the wrong side. Caught against the game's own frame: the two characters sit at OAM y=32, two
metatiles from the FAR wall, and were drawn against the near wall; the rock cluster at room rows
5-6 was drawn above the lone rock at row 3.

## 4. 8x16 sprites took their lower half from the wrong tile

An 8x16 OBJ is tiles n and n+1, which are CONSECUTIVE in VRAM — in a 16-wide atlas that is the slot
to the RIGHT, not below. The code spanned two atlas ROWS, so the lower half came from tile n+16.
Each half now gets its own quad and its own single-tile UVs. The sprite atlas also baked OBJ
palette 0 into every pixel; it now stores colour indices with the palette applied in the shader,
so all eight OBJ palettes work.

## Also

Removed a gamma 1/1.45 lift from `gbc_correct`. It was added by eye to fight a darkness whose real
cause was #1 (wrong tiles) — with the art correct it only washed the colour out.

Verified: DX cave room and DMG interior both render the same furniture, walls and characters, in
the same places, as the game's own frame for that instant.
