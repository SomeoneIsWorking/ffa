---
id: 56
title: The extraction gate never exercises DX colour — both fixtures are base-ROM DMG shades
status: open
symptom: check-extract.sh reports 'pixel-identical to the machine's own picture' across 2 fixtures, and passed unchanged through a colour bug that put every DX-rendered pixel one value below the game on 2414 of 20480 pixels.
tags: gate,dx,palette,instrument
created: 2026-08-12
updated: 2026-08-12
---

## The gap

`check-extract.sh` compares `render_room`'s output against SameBoy's framebuffer pixel for pixel and
is the project's strongest extraction check. Both its fixtures run the BASE ROM, where `dx_colour`
returns None and the renderer uses the four DMG shades. **So the entire DX colour path — two
selector tables, two sentinels, the palette block, the per-tile palette index, and the 5-bit-to-8-bit
expansion — is outside the gate.**

It was not a theoretical gap. `dump_room` expanded 5-bit channels with `v * 255 // 31` under a
comment claiming it matched `src/core/gbc_correct`; both halves were wrong (gbc_correct is a
channel-mixing correction matrix used by the live diorama, not an expansion, and the floor division
sits one below SameBoy on most values). Measured against the game's own screenshot of map $09 (4,2):
**2414 of 20480 room pixels differed, every one by exactly 1 in each channel.** The gate was green
throughout, because its fixtures never render a DX pixel.

## What the ad-hoc check did, and what it should become

`--goto-script` into a room, `--screenshot` for SameBoy's own picture, render the same room from the
ROM, compare. After fixing the expansion to `(v << 3) | (v >> 2)`:

    map $09 (4,2)   20141 of 20480 px identical (98.3%)
    map $08 (4,4)   20141 of 20480 px identical (98.3%)

The residual 339 px is IDENTICAL on both rooms and is the player and chest sprites, which a ROM
render structurally cannot have — the same class `check_extraction.py` already subtracts via OAM.

## The fix

Add a DX fixture to the gate. Everything needed exists: `--goto-script` reaches any of the 1100
rooms, `--dx` supplies the image, `--screenshot`/`--dump-oam`/`--dump-state` supply the oracle, and
`check_extraction.py` already does OAM-aware pixel comparison. It is wiring, not new machinery. Pick
rooms that DISCRIMINATE — one plain-table room, one sentinel-0 room, one on a map where the two
selector tables disagree — so the fixture can fail for each of the reasons the derivation can be
wrong.
