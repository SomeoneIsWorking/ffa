---
id: 56
title: The extraction gate never exercises DX colour — both fixtures are base-ROM DMG shades
status: resolved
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

### Resolution (2026-08-12)
Gate extended and MUTATION-TESTED. check-extract.sh now runs three DX-colour fixtures reached with --goto-script, alongside the two base-ROM replays: $09 (4,2) template/sentinel-0, $08 (4,4) template/tables-disagree (8 vs 32), $00 (5,5) RLE/tables-disagree (1 vs 26). Five fixtures, all green, 312 of 320 cells pixel-identical on each DX room with every difference under a sprite.

The first attempt's failures were MY fixture wiring, not defects: --rom was the BASE ROM while the machine ran the DX image, so tile graphics were decoded from the wrong image — the same trap the harvest-grid check above it already warns about. Passing the DX image as --rom too took all three from 64 differing cells to 8.

Proved it can FAIL, by reintroducing each bug these fixtures exist to catch:
  sentinel read literally (#51)      $09 (4,2) REJECTS; the other two pass
  palette from the attribute table (#53)  $08 (4,4) and $00 (5,5) REJECT; $09 passes
  old v*255//31 expansion (#56)      all three REJECT
  clean tree                          all three OK
$09 passing the second mutation is correct and is why the other two rooms are there — its two selectors agree, so it structurally cannot see that bug. Each fixture fails for its own reason and the set covers all three.

Rooms also had to DISPLAY: map $00 (1,0) and (10,9) come up blank after a warp with LCDC $e7 and scroll 0, and a blank capture verifies nothing. check_extraction now refuses a uniform picture with COMPARED NOTHING instead of reporting 320 differing cells, so a regression into blankness cannot read as a decode fault. Why those rooms are blank is unexplained and is not blocking — noted here rather than chased.

### Reopened (2026-08-12)
REOPENED: cut from three DX fixtures to one. The warp path changed underneath them (issue #57 — --goto-script was running a redundant synthetic load on top of the script), which changed what the machine displays, so two of the three now fail for reasons that are not decode faults: $09 (4,2) is a sentinel room whose true block is now 234 rather than the predicted 31, so a fixture there would gate a belief; $00 (5,5) shows the STATUS WINDOW over its bottom rows after a clean load, 72 cells the ROM render cannot draw. $08 (4,4) remains and is the discriminating one — mutation testing showed it alone rejects taking the palette from the attribute table. To restore the other two: exclude rows at/below WY when the window is enabled, and settle the sentinel question first.

## Resolution (2026-10-04) — the gate can now fail, and is shown failing

**The reopen note above is superseded.** The gate is not cut from six DX fixtures to one; it now runs
**six DX fixtures** plus the two base replays, and then runs a mutation harness that asks the gate whether
it can reject a broken decoder at all.

`tools/extract/dx_palette.py` is the single owner of the derivation — both tables, both sentinels, the
block fetch, the 5-bit expansion, the per-tile index, world coverage — and refuses rather than inventing a
colour. `dump_room.dx_colour` and `dx_attrs.palette_selector_from_rom` / `palettes_from_rom` /
`palette_path` now delegate to it. `tools/extract/dx_selftest.py` is the mutation harness. Each fixture is
chosen because a *different* fault class needs it:

| fixture | rejects |
| --- | --- |
| `$09 (4,2)`, `$0b (2,2)`, `$0c (0,3)`, `$07 (1,1)` | sentinel → `$1f`; sentinel → block 0 |
| all six | `v*255//31` expansion; block stride `$40` → `$20` |
| `$08 (4,4)` | block taken from the attribute table (#53); page taken from the palette table; the two tables collapsed |
| `$0e (2,2)` | non-sentinel block fetch, with no sentinel reasoning in the picture |

**The gate was shown going red by mutating the real tree, not a copy:**

```
sed -i 's/^        return (SENTINEL_BLOCK,$/        return (0x1F,   # IN-TREE MUTATION/' tools/extract/dx_palette.py
bash scripts/check-extract.sh      # EXIT=1
FAIL — 312 differing cell(s) are NOT under any sprite and are therefore a tile decode fault
FAIL: the DX colour gate could not reject a mutated decoder
```

Reverted afterwards. `tools/extract/check_extraction.py` exits 0 clean and **exit 1 under every injected
mutation**.

**One fault class is reported as uncovered rather than implied:** the `& 0x07` on the per-tile palette
index. Bank `$12` has 3700 bytes above 7 over 93 pages, but only rooms `$01 (7,5)` and `$0f (7,0)` use them
and neither renders clean.

**A trap worth keeping, documented in `dx_attrs.compare`'s header:** **VRAM is not a valid witness for
attributes.** On room `$08 (4,4)` the live bank-1 attribute map reproduces 218 differing cells while the
ROM-side page reproduces 0; the same inversion appears on `$05`, `$07` and `$0e`. The attributes are
rewritten after the room is on screen, so scoring against VRAM measures the rewrite, not the decode.
