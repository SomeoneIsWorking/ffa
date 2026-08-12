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

### Note (2026-08-12)
## Attempt 1: the tooling is ready, the FIXTURES are not. Gate NOT extended.

Two real improvements landed and are tested:

* `check_extraction.py --dx-image` — renders with the derived DX colour instead of DMG shades, so
  the two selector tables, both sentinels, the palette block, the per-tile palette index and the
  5-bit expansion can all fail there. It REFUSES (exit 2) if the image path is missing rather than
  silently falling back to grey, which would compare a grey render against a colour screenshot and
  report a fault that is not one.
* **template maps are decoded now.** The gate used to print "SKIPPED: template maps are not decoded
  (a decode attempt scored 1/80 against this very room)" — true when written, stale since
  `decode_template_room` landed, and it was silently excusing **11 of the 16 maps, the caves among
  them**. It now decodes both encodings and prints which.

**The gate itself was NOT extended, because my three candidate fixtures all fail for reasons that
are not decode faults, and shipping a red gate is worse than shipping none.** Recorded so the next
attempt starts here rather than rediscovering it:

    $00 (1,0)   the machine's screenshot is UNIFORM BLACK, though wVideoLCDC=$e7 (LCD and BG on),
                scroll 0, state $00, and the grid matches 80/80. All 320 cells 'differ' against a
                picture that shows nothing. Adding --frames to settle does not help: it makes the
                warp itself fail ('after 600 frames the game is in map $07 (1,1)'), so --frames and
                --goto-script interact and the ordering needs looking at.
    $09 (4,2)   64 differing cells, only 8 under a sprite. My ad-hoc comparison of the SAME room
                scored 20141/20480 px (98.3%) with every difference a sprite colour, so 339
                scattered pixels are touching 64 cells while OAM only excuses 8. Either the gate
                run has different sprites from my ad-hoc run, or the OAM cover set is too tight
                for sprites drawn across cell boundaries.
    $08 (4,4)   same shape of failure.

**What the next attempt must establish FIRST, before wiring anything:** that a warped room actually
DISPLAYS. A uniform screenshot is the classic broken-instrument tell and must be refused explicitly
— `check_extraction` should treat a single-colour reference picture as 'compared nothing' and say
so, exactly as it already does for a non-tile-aligned scroll, instead of reporting 320 differing
cells.
