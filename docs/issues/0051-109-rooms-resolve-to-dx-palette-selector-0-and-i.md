---
id: 51
title: 109 rooms resolve to DX palette selector 0 and render white-on-black — selector 0 is a SENTINEL for block 31
status: resolved
symptom: A sweep of 32 rooms across all 16 maps found three (map $09 (4,2) and (4,3), map $0b (7,5)) drawn as white outlines on black, which does not look like a cave.
tags: dx,palette,render
created: 2026-08-12
updated: 2026-08-12
---

## REVERSED 2026-08-12 — the rooms are NOT black and white, and this issue's own evidence was circular

**The finding below is wrong and the mechanism behind it is now understood.** A table entry of 0 is
a SENTINEL, not block 0: the game programmes **block 31**, which is dark blue and teal, not block 0,
whose palette 0 is literally white `(31,31,31)` on black.

**CORRECTION to my own first wording, made the same day after LOOKING at the game.** I wrote "so the
109 rooms were never white-on-black in the game; the derivation was", and that overstated it. The
rooms ARE dark: `--goto-script` into map $09 (4,2) and screenshotting SameBoy shows a black room
with green cave outlines. What was wrong is the OUTLINE COLOUR — block 0 draws them white, block 31
draws them green/teal — not the darkness. The symptom line at the top of this issue ("white outlines
on black... does not look like a cave") was half right: it is a dark cave, and it looked wrong
because the outlines were the wrong colour.

The ROM render now agrees with the game's own picture on that room at **20141 of 20480 pixels
(98.3%)**, the residual being the player and chest sprites, which a ROM render structurally cannot
have.

**Why this issue certified the wrong answer.** Its evidence was three rooms re-read with `--goto`,
which lands the room by guest-calling `drawRoomFromMap` and **never reprograms the palette**. The
palette left in CGB RAM was the boot palette — and the boot palette IS block 0. So the prediction
said "block 0", the machine still held block 0, and they agreed 32/32. **The agreement was
guaranteed by construction and measured nothing.** This is exactly the failure the project rule
about instruments that cannot show the other answer is written against, and the 32/32 read as proof.

Re-read with `--goto-script`, which runs the ROM's own load sequence to `scriptOpCodeEND`, the same
three rooms give block 31, not block 0:

    map $0b (0,0)   old dump -> block 0    full script warp -> block 31   (16/64 bytes differ)
    map $09 (4,2)   old dump -> block 0    full script warp -> block 31
    map $0a (1,1)   old dump -> block 0    full script warp -> block 31

And the rule generalises: nine table-zero rooms across seven maps ($05 $06 $08 $09 $0a $0b $0f) all
programme block 31, 64/64 bytes each. Ruled out that it is merely the previous palette persisting —
the pre-warp palette is block 0, and the result is 31.

`--goto` is now DISTRUSTED for any palette question; it remains fine for landing a
room. The fix is in the three derivation sites, and the whole settled-dump corpus now scores 19 of
20 rooms exactly across 13 of the 16 maps.

## The original, WRONG conclusion, kept because the way it fooled me is the lesson

Not a bug. The oracle that was missing — the machine actually IN one of those rooms — now exists:
`--goto MAP:X,Y` drives the ROM's OWN room loader (`drawRoomFromMap`, bank 01) through a guest
call, so the palette RAM afterwards is what the game programmed, not what this port thinks it
would. Then `--dump-palettes` against `dx_attrs.palettes_from_rom`:

    map $09 (4,2)   predicted selector 0    32/32 colours EXACT
    map $0b (0,0)   predicted selector 0    32/32 colours EXACT
    map $0a (1,1)   predicted selector 0    32/32 colours EXACT
    map $00 (10,9)  predicted selector 5    32/32 colours EXACT   (control, no warp)
    map $03 (2,2)   predicted selector 10   32/32 colours EXACT   (control)
    map $0d (0,1)   predicted selector 8    32/32 colours EXACT   (control)

Selector 0's block really is green/black/black/white, the caves really do use it, and the
white-on-black rooms are the game's own picture. The suspicion that block 0 "looked like a default
the caves were falling into" was wrong: no room of the two outdoor maps selects it because those
maps' tables point elsewhere, not because 0 is a fallback.

**Do not chase the appearance.** Caves `$03`/`$14` are DITHER — a 50% checkerboard faking a
mid-tone — and a checkerboard of black and white in a palette with two black entries is a hard
checker rather than a grey. That is the ROM's own art in the ROM's own palette.

## A different mismatch turned up while checking, and it is NOT this issue

Two maps do not match their predicted block: map $08 (1,4) and (6,5) at 10/32 for selector 8, and
map $0e (1,5) at 7/32 for selector 4. It is not a fade (45 settle frames changed nothing) and not
an index error (the live palette matches no ROM block at all). The STRUCTURE matches — the same
colour repeats in the same slots as the prediction — with the intensities shifted. Filed as
issue #53.

## What was originally measured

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

## More of the world is affected than the first sweep suggested

The uniform-room sweep for the FFA rule rendered 32 more rooms and **8 of them are the white-on-black
case** — map `$09` (4,2) and (4,3), `$0a` (0,6) and (1,1), `$0b` (0,0) and (2,2), `$0c` (0,3) and
(0,4). A quarter of that sample, against 9.9% of the world overall, because selector-0 rooms
cluster in the caves and the caves are where the uniform rooms are.

**The attribution was checked, not read off the thumbnails.** All eight resolve to selector 0.
The four other cave rooms in the same sweep — `$08` (1,4), `$08` (6,5), `$0d` (0,1), `$0d` (1,1) —
look normal and all four resolve to selector 8. Twelve rooms, no crossover in either direction.
The symptom tracks the selector exactly, which is what makes this worth settling rather than
shrugging at: whatever is happening, it is not noise in the renderer.

Also worth recording, because it changes what the symptom means: caves `$03` and `$14` are DITHER
tiles — a 50% checkerboard the Game Boy uses to fake a mid-tone. In a palette whose entries are
black, black and white, a dither reads as a hard checkerboard rather than as a mid-grey, which is
part of why these rooms look as stark as they do. That is evidence about the SYMPTOM's severity,
not about whether the selector is right, and it does not settle anything.

## Related

Claims C036-C038 (the DX room palette derivation) are what this would falsify if the derivation
turns out wrong; they were verified on six scenes and 320/320 room cells across two maps, none of
which was a selector-0 room. That is the gap: the claims are true of what they were tested on and
say nothing about this 9.9%.

### Reopened (2026-08-12)
RESOLVED 2026-10-04 — and the sentinel is $ea, not $1f: the block-31 answer rests on contaminated captures. Every dump behind the 'selector 0 is a SENTINEL for block $1f' conclusion was taken through --goto-script while it ALSO ran a redundant synthetic drawRoomFromMap call (issue #57). Re-captured through the fixed path, map $09 (4,2) — one of this issue's own three rooms — programmes block 234, not 31. So the mechanism half stands (the DX code at bank $10:$405e really does contain cp $00 / ld a,$1f, conditional on [$c00c]) but the OBSERVED behaviour after a clean load does not match it, and 234 is the same effects-region block the $7f computed path yields. What is NOT in doubt: these rooms are not white-on-black, and the original white-on-black reading came from --goto never reprogramming palettes at all. What IS open: which block a table-zero room actually uses in normal play, and whether [$c00c] gates the substitution.

## Resolution (2026-10-04) — the sentinel is block `$ea`, and `$c00c` is not a flag

DX lives in patch banks `$10-$13`, which the base-ROM disassembly does not cover, so it was read with a
small auditable SM83 decoder (bank0 mapped at `$0000`). The decompilation, in the DX image's own bytes:

```
bank $11:$4000   ld a,[$c400] / and $7f / add $41 / ld h,a / ld a,[$c401] / ld l,a / ld a,[hl]
                 ld [$dc00],a                        <- ATTRIBUTE page selector
                 ld a,h / add $20 / ld h,a / call $4020 / ld [$dc02],a   <- PALETTE selector
bank $11:$4020   ld a,[hl] / cp $7f / ret nz / call $7f00
bank $10:$4050   push af / cp $00 / jr nz,$4064 / push af / ld a,[$c00c] / cp $00 / jr z,$4063
                 pop af / ld a,$1f / push af / jr $4064 / pop af
                 ld e,$00 / srl a / srl a / add a,$41 / ld h,a / pop af / (add a,a)x6 / ld l,a
bank $10:$7f00   push bc/de/hl/af
                 $7f04 jr nz,$7f10
                 $7f06 ldh a,[$45] / cp $30 / jr c,$7f46 / $7f0c ld a,$ef / jr $7f25
                 $7f10 call $7f30 / cp $00 / jr z,$7f25 / $7f17 call $7f90 / call $4050
                 $7f25 ld a,$ea                 $7f27 call $4050
```

Two facts overturn the old belief:

1. **`$c00c` is not a flag.** `rom.sym` and `memory.asm` put `wOAMBuffer` at `$c000` with `ds 1` +
   `._01: ds 7` + `._08: ds 8` + `._10: ds 144` = `$c000-$c09f`, four bytes per sprite. `$c00c` is **OAM
   shadow entry 3's `Y+16` byte** — live sprite state. So the `ld a,$1f` at `$405e` is gated on a sprite
   being on screen and was never ROM-derivable.
2. **`$7f25`'s `ld a,$ea` overwrites A**, so both `jr $7f25` sites — and `$7f00` is the entry a scene load
   uses with `LCDC=$e7` — program **block `$ea` (234)**. The `$1f` path is not the one taken.

Measured on the machine (`--goto-script` with `--dump-palettes`, the block read straight from bank `$10`):
**32 of 32 BG colours exact** for block `$ea` on rooms `$09 (4,2)`, `$0b (2,2)`, `$0c (0,3)`, `$07 (1,1)`.
Block `$1f` scores **4 of 32**; block `0` scores **1 of 32**. The ROM-only render of `$09 (4,2)` is now a
blue/teal cave rather than white-on-black.

**Coverage, counted from the real tables — 1100 rooms over 16 maps:**

| | before | after |
| --- | --- | --- |
| correct palette block | **985 / 1100 (89.5 %)** | **1094 / 1100 (99.5 %)** |
| answered from the **wrong** block | 109 (9.9 %) | **0** |
| answered only as a guess (`$7f`, needs live `[$d7d4]`) | 6 | 6 |
| DX rooms in the extraction gate | 1 | **6** |

The old 985 = 1100 − 109 sentinel − 6 computed, and all 985 are corroborated: the block equals the table
byte with 32/32 colours on every non-sentinel room measured.

**Recorded as branches that are *not* the derivation, so nobody re-derives them wrongly:** `$7f90`
(`A = (BGP ? $f0-$f3 : ...) − 10 : − 6`, needs live state, reachable only at `LCDC $10-$3f`) and `$7f60`
(keyed on `wVideoBGP`, the darkness system, not room identity).

**Still not recovered:** the 6 `$7f` rooms (maps `$02`/`$03`/`$04`, two each) need live `[$d7d4]` and are
logged as a guess, never asserted.
