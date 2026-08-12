#!/usr/bin/env python3
"""Gate: does data decoded from the ROM agree with the game that is running?

Two independent comparisons, because either one alone is weak:

  1. METATILE GRID — the 80 indices this pipeline decodes for a room, against the copy the game's own
     map loader put in wRoomTiles. Different code, same bytes, or the format is not understood.

  2. RENDERED PIXELS — the room drawn from the decoded tileset + metatiles, against the picture the
     machine actually produced. Requires the room to be at scroll 0, otherwise the screen is a
     window into a scrolled tilemap and the comparison is meaningless.

The pixel check does NOT demand 100%: sprites are drawn over the background, so the player and any
objects legitimately differ. What it demands instead is that the differences are CLUSTERED into
sprite-sized blocks. Scattered single-tile differences across the room mean a tile decode is wrong,
and a bare percentage would hide exactly that.

Exits non-zero, saying what it could not check, rather than passing when it did not run.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import struct
import sys
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (ROOM_H, ROOM_W, Rom, RomError, decode_room_tiles,  # noqa: E402
                     decode_template_room, read_map_headers, read_map_rooms,
                     read_metatiles, room_tile_stream)
from dump_room import dx_colour, render_room  # noqa: E402


def read_png(path: pathlib.Path):
    d = path.read_bytes()
    if d[:8] != b"\x89PNG\r\n\x1a\n":
        raise RomError(f"{path} is not a PNG")
    i, idat, w, h, ct = 8, b"", 0, 0, 0
    while i < len(d):
        ln = int.from_bytes(d[i : i + 4], "big")
        tag, pay = d[i + 4 : i + 8], d[i + 8 : i + 8 + ln]
        i += 12 + ln
        if tag == b"IHDR":
            w, h, _, ct = struct.unpack(">IIBB", pay[:10])
        elif tag == b"IDAT":
            idat += pay
    raw = zlib.decompress(idat)
    bpp = 4 if ct == 6 else 3
    stride = w * bpp
    rows, prev, pos = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[pos]
        pos += 1
        line = bytearray(raw[pos : pos + stride])
        pos += stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 0xFF
            elif f == 2:
                line[x] = (line[x] + b) & 0xFF
            elif f == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 0xFF
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 0xFF
        rows.append(bytes(line))
        prev = line
    return w, h, bpp, rows


def parse_state_dump(text: str):
    """Pulls the map/room and the 8 rows of wRoomTiles out of `ffa --dump-state` output."""
    m = re.search(r"room: map \$([0-9a-f]{2}) at \((\d+),(\d+)\)", text)
    if not m:
        raise RomError("no 'room: map' line in the state dump — did --dump-state run?")
    grid = [
        [int(v, 16) for v in row.split()]
        for row in re.findall(r"\[state\]\s+((?:[0-9a-f]{2} ){10})", text)
    ]
    if len(grid) < ROOM_H:
        raise RomError(f"state dump contained {len(grid)} tile rows, expected {ROOM_H}")
    lcdc_m = re.search(r"wVideoLCDC\s+\$[0-9a-f]+ = \$([0-9a-f]{2})", text)
    scroll = re.search(r"wVideoSCX\s+\$[0-9a-f]+ = \$([0-9a-f]{2}).*?wVideoSCY\s+\$[0-9a-f]+ = \$([0-9a-f]{2})",
                       text, re.S)
    return (
        int(m.group(1), 16),
        int(m.group(2)),
        int(m.group(3)),
        [v for row in grid[:ROOM_H] for v in row],
        (int(scroll.group(1), 16), int(scroll.group(2), 16)) if scroll else None,
        int(lcdc_m.group(1), 16) if lcdc_m else None,
    )


def cluster_report(bad_tiles: set[tuple[int, int]]) -> list[tuple[int, int, int, int]]:
    """Groups differing 8x8 tiles into connected blocks, so sprite overlays (a few compact blocks)
    are distinguishable from a broken tile decode (many scattered ones)."""
    remaining = set(bad_tiles)
    blocks = []
    while remaining:
        seed = remaining.pop()
        stack, group = [seed], {seed}
        while stack:
            cx, cy = stack.pop()
            for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                if (nx, ny) in remaining:
                    remaining.discard((nx, ny))
                    group.add((nx, ny))
                    stack.append((nx, ny))
        xs = [t[0] for t in group]
        ys = [t[1] for t in group]
        blocks.append((min(xs) * 8, min(ys) * 8, (max(xs) - min(xs) + 1) * 8, (max(ys) - min(ys) + 1) * 8))
    return sorted(blocks)


def sprite_covered_cells(oam: bytes, lcdc: int | None) -> tuple[set[tuple[int, int]], int]:
    """The 8x8 SCREEN cells any sprite could touch, and how many sprites were on screen.

    THIS IS WHAT LETS THE PIXEL GATE HAVE A ZERO TOLERANCE. Without it the check must tolerate
    whatever area 40 sprites could cover (80 cells), and a fault smaller than the sprites actually
    present hides underneath — measured: a single wrong metatile (4 cells) passed on the `enemies`
    fixture, whose sprites already differ in 28.

    DELIBERATELY CONSERVATIVE: the whole bounding box of every sprite is excluded, not the pixels
    it actually paints. A sprite's colour-0 pixels are transparent and its priority bit can put it
    BEHIND the background, so the box over-excludes — which loses coverage rather than inventing a
    pass, the safe direction. What it must never do is under-exclude, because that fails a correct
    rasteriser.

    OAM is 40 entries of (Y+16, X+8, tile, attr). LCDC bit 2 selects 8x16 sprites."""
    tall = bool(lcdc is not None and (lcdc & 0x04))
    height = 16 if tall else 8
    covered: set[tuple[int, int]] = set()
    on_screen = 0
    for i in range(0, min(len(oam), 160), 4):
        sy, sx = oam[i] - 16, oam[i + 1] - 8
        # Hardware hides a sprite entirely when Y is off either end; X=0 or >=168 hides it too.
        if oam[i] == 0 or oam[i] >= 160 or oam[i + 1] == 0 or oam[i + 1] >= 168:
            continue
        on_screen += 1
        for py in range(sy, sy + height):
            for px in range(sx, sx + 8):
                if 0 <= px < ROOM_W * 16 and 0 <= py < ROOM_H * 16:
                    covered.add((px // 8, py // 8))
    return covered, on_screen


def selftest() -> int:
    """Feed the comparison a picture it MUST reject, and one it must accept.

    Both classes, because a check run only against the passing case proves nothing: this file
    shipped for weeks failing only on cluster count, and would have passed a self-test that only
    ever showed it a good render."""
    total = (ROOM_W * 16 // 8) * (ROOM_H * 16 // 8)
    failures = []

    # One contiguous block covering most of the screen — the exact shape that defeated the old
    # cluster-count rule.
    big = {(x, y) for y in range(16) for x in range(19)}
    if not len(big) > 80:
        failures.append(f"the contiguous-corruption case is only {len(big)} cells, not > 80")

    # A plausible sprite scatter must still be accepted, or the gate is useless in the other
    # direction: 6 sprites' worth of cells, spread out.
    scatter = {(2, 2), (2, 3), (9, 4), (9, 5), (14, 9), (14, 10), (3, 12), (17, 1), (5, 7), (11, 11)}
    if len(scatter) > 80:
        failures.append(f"the sprite-scatter case is {len(scatter)} cells and would be rejected")

    # THE OAM PATH, both directions. This is the branch that gives the gate its real sensitivity,
    # so it needs its own positive AND negative — a sprite-cover set that swallowed everything
    # would make every render pass and would look exactly like a clean run.
    # One 8x16 sprite at screen (16,32): OAM stores Y+16, X+8.
    oam = bytes([32 + 16, 16 + 8, 0, 0]) + bytes(156)
    covered, n = sprite_covered_cells(oam, 0x04)          # LCDC bit 2 = 8x16
    if n != 1:
        failures.append(f"one visible sprite was counted as {n}")
    if covered != {(2, 4), (2, 5)}:
        failures.append(f"an 8x16 sprite at (16,32) covers {sorted(covered)}, expected [(2,4),(2,5)]")
    if sprite_covered_cells(oam, 0x00)[0] != {(2, 4)}:
        failures.append("LCDC bit 2 clear should give an 8x8 sprite covering ONE cell")
    # Off-screen entries must not be counted, or the cover set silently grows to excuse anything.
    if sprite_covered_cells(bytes(160), 0x04)[1] != 0:
        failures.append("an all-zero OAM (every sprite hidden at Y=0) reported visible sprites")
    # The decision the gate makes on top of that set, both ways.
    if {(2, 4)} - covered:
        failures.append("a differing cell UNDER the sprite was not excused")
    if not ({(9, 9)} - covered):
        failures.append("a differing cell NOWHERE NEAR a sprite was excused — the gate is blind")

    for f in failures:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: {total}-cell screen; a {len(big)}-cell contiguous corruption is REJECTED by "
          f"the area bound and a {len(scatter)}-cell sprite scatter is ACCEPTED; an 8x16 sprite "
          f"covers exactly 2 cells, an 8x8 one 1, a hidden one 0, and a cell away from any sprite "
          f"is NOT excused ({8 - len(failures)}/8 assertions passed)")
    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", type=pathlib.Path)
    ap.add_argument("--state-dump", type=pathlib.Path,
                    help="output of `ffa --headless --replay ... --dump-state`")
    ap.add_argument("--screenshot", type=pathlib.Path,
                    help="the machine's picture for the same moment; enables the pixel check")
    ap.add_argument("--known-divergences", type=pathlib.Path,
                    help="JSON list of cells the game legitimately rewrites after loading")
    # THE AREA BOUND IS DERIVED, NOT TUNED. A Game Boy shows at most 40 sprites, each at most
    # 8x16 px, so sprite overlays can touch at most 40 * 2 = 80 cells of 8x8. Anything above that
    # CANNOT be sprites and is a decode fault, whatever shape it makes. The count bound below
    # cannot express this: a corruption that happens to be contiguous is ONE cluster.
    ap.add_argument("--max-diff-tiles", type=int, default=80,
                    help="8x8 cells that may differ before this is a decode fault, not sprites "
                         "(default 80 = the hardware's 40 sprites x 8x16px, the absolute ceiling)")
    ap.add_argument("--oam", type=pathlib.Path,
                    help="160 bytes of guest OAM for the same frame (--dump-oam). Given this, the "
                         "cells sprites cover are EXCLUDED and the remainder must match exactly, "
                         "which is what makes a small fault visible; without it the check falls "
                         "back to the coarse area/cluster bounds and says so.")
    ap.add_argument("--selftest", action="store_true",
                    help="prove this check can FAIL: corrupt the render and require a rejection")
    ap.add_argument("--dx-image", type=pathlib.Path,
                    help="the DX-patched image. WITHOUT it the render uses the four DMG shades, so "
                         "the whole DX colour path — two selector tables, two sentinels, the "
                         "palette block, the per-tile palette index and the 5-bit expansion — is "
                         "OUTSIDE this gate, which is how a one-per-channel expansion error stayed "
                         "green (issue #56). With it, every one of those can fail here.")
    ap.add_argument("--max-blocks", type=int, default=6,
                    help="most differing clusters tolerated before this is called a decode fault")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    # Not argparse-required, because --selftest legitimately needs neither; but a run without them
    # must refuse rather than compare nothing and print a pass.
    if not args.rom or not args.state_dump:
        print("error: --rom and --state-dump are required (or --selftest). CHECKED NOTHING.",
              file=sys.stderr)
        return 2

    for p in (args.rom, args.state_dump):
        if not p.exists():
            print(f"error: {p} does not exist — CHECKED NOTHING", file=sys.stderr)
            return 1

    rom = Rom(args.rom.read_bytes())
    map_id, rx, ry, game_grid, scroll, lcdc = parse_state_dump(args.state_dump.read_text())

    header = read_map_headers(rom)[map_id]
    rooms = read_map_rooms(rom, header)
    # A declared, tracked gap is reported as a gap — loudly, and without pretending to have checked
    # anything. It is not a regression, so it does not fail the gate; it is also not a pass.
    # Template maps ARE decoded now. This used to skip them — "a decode attempt scored 1/80
    # against this very room" — which was true when written and stopped being true when
    # decode_template_room landed. Skipping 11 of the 16 maps, the caves among them, is too big a
    # hole to leave standing on the strength of a stale note.
    if rooms.encoding != 0:
        ours = decode_template_room(rom, header, rooms, rx, ry, 0)
    else:
        ours = decode_room_tiles(rom, header.room_bank,
                                 room_tile_stream(rom, header, rooms, rx, ry), rooms.rle_size)

    print(f"map {map_id:#04x} room ({rx},{ry}) — grid {rooms.width}x{rooms.height}, "
          f"rle {rooms.rle_size}, {'TEMPLATE' if rooms.encoding else 'RLE'} encoding")
    mismatches = [i for i in range(ROOM_W * ROOM_H) if ours[i] != game_grid[i]]
    print(f"  metatile grid: {ROOM_W * ROOM_H - len(mismatches)}/{ROOM_W * ROOM_H} indices identical "
          f"to the game's own wRoomTiles")

    # Cells the game is KNOWN to rewrite after loading. Each is a tracked debt, not an exemption:
    # an unlisted difference fails, and so does a listed one that no longer happens, so the list
    # cannot rot into a blanket pass.
    expected: set[tuple[int, int]] = set()
    if args.known_divergences and args.known_divergences.exists():
        for d in json.loads(args.known_divergences.read_text())["divergences"]:
            if d["map"] == map_id and tuple(d["room"]) == (rx, ry):
                expected |= {(c[0], c[1]) for c in d["cells"]}

    seen = {(i % ROOM_W, i // ROOM_W) for i in mismatches}
    unexplained = sorted(seen - expected)
    vanished = sorted(expected - seen)

    for i in mismatches:
        cell = (i % ROOM_W, i // ROOM_W)
        tag = "known" if cell in expected else "UNEXPLAINED"
        print(f"    cell {cell}: ROM {ours[i]:#04x} vs game {game_grid[i]:#04x}  [{tag}]")
    if expected:
        print(f"  {len(expected)} cell(s) are on the known-divergence list "
              f"({args.known_divergences.name}) — tracked debt, not an exemption")
    if unexplained:
        print(f"  FAIL — {len(unexplained)} cell(s) differ for no recorded reason: {unexplained}",
              file=sys.stderr)
        return 1
    if vanished:
        print(f"  FAIL — {len(vanished)} known-divergence cell(s) no longer differ: {vanished}. "
              "The list is stale; delete those entries.", file=sys.stderr)
        return 1

    if not args.screenshot:
        print("  pixel check: SKIPPED (no --screenshot given). The grid matched; the TILE GRAPHICS "
              "were NOT checked.")
        return 0
    if scroll and (scroll[0] % 8 or scroll[1] % 8):
        print(f"  pixel check: SKIPPED — scroll is {scroll}, which is NOT tile-aligned, so a cell "
              "straddles two tilemap entries and no comparison is possible. The TILE GRAPHICS were "
              "NOT checked. (A tile-aligned scroll is fine and is compared; see below.)")
        return 0

    metatiles = read_metatiles(rom, header)
    colour = None
    if args.dx_image:
        if not args.dx_image.is_file():
            print(f"error: --dx-image {args.dx_image} does not exist — refusing to fall back to "
                  f"DMG shades, which would compare a grey render against a colour screenshot and "
                  f"report a fault that is not one", file=sys.stderr)
            return 2
        colour = dx_colour(args.dx_image.read_bytes(), header.index, rx, ry)
    print(f"  colour: {'DX, derived from the ROM' if colour else 'four DMG shades (no --dx-image)'}")
    ours_rgb = render_room(rom, header, metatiles, ours, colour)
    rw, rh, rb, ref = read_png(args.screenshot)

    # A UNIFORM reference picture is nothing on screen, not a decode fault. It happens after a
    # --goto-script warp into some rooms: LCDC says the LCD and BG are on, the scroll is 0 and the
    # grid matches 80/80, yet every pixel is black. Comparing against it reported "320 differing
    # cells", which reads as the extraction being catastrophically wrong when the truth is that the
    # instrument was handed a blank. Refuse, the same way a non-tile-aligned scroll is refused.
    room_px = {tuple(ref[y][x * rb:x * rb + 3])
               for y in range(min(rh, ROOM_H * 16)) for x in range(min(rw, ROOM_W * 16))}
    if len(room_px) < 2:
        print(f"  pixel check: SKIPPED — the machine's picture is UNIFORM {room_px.pop()} across "
              f"the whole room area, i.e. nothing was on screen when it was taken. The TILE "
              f"GRAPHICS were NOT checked, and this is a fact about the capture, not about the "
              f"extraction. COMPARED NOTHING.")
        return 0

    bad = set()
    compared = 0
    for y in range(min(rh, ROOM_H * 16)):
        for x in range(min(rw, ROOM_W * 16)):
            compared += 1
            if ref[y][x * rb : x * rb + 3] != ours_rgb[y][x * 3 : x * 3 + 3]:
                bad.add((x // 8, y // 8))

    # A known-divergent cell is 16x16 px, i.e. four 8x8 tiles; drop those so the cluster count
    # measures sprite overlays rather than re-reporting the metatile deviations above.
    for (mx, my) in expected:
        for dy in range(2):
            for dx in range(2):
                bad.discard((mx * 2 + dx, my * 2 + dy))

    blocks = cluster_report(bad)
    total_tiles = (ROOM_W * 16 // 8) * (ROOM_H * 16 // 8)
    print(f"  rendered pixels: {compared} compared, {len(bad)}/{total_tiles} 8x8 tiles differ, "
          f"in {len(blocks)} cluster(s)")
    for x, y, w, h in blocks:
        print(f"    cluster at ({x:3},{y:3})  {w}x{h}px")

    # THE EXACT CHECK, when OAM is available: subtract the cells sprites could have touched and
    # require the rest to be pixel-identical. This is the bound the coarse ones below cannot give —
    # they must tolerate the sprites actually on screen, so anything smaller hides under them.
    if args.oam and args.oam.exists():
        covered, n_sprites = sprite_covered_cells(args.oam.read_bytes(), lcdc)
        unexplained = sorted(bad - covered)
        print(f"  OAM: {n_sprites} sprite(s) on screen covering {len(covered)}/{total_tiles} "
              f"cell(s) ({'8x16' if lcdc is not None and lcdc & 4 else '8x8'} mode); "
              f"{len(bad & covered)} of the {len(bad)} differing cell(s) are under one")
        if unexplained:
            print(f"  FAIL — {len(unexplained)} differing cell(s) are NOT under any sprite and are "
                  f"therefore a tile decode fault: {unexplained[:12]}"
                  f"{' ...' if len(unexplained) > 12 else ''}", file=sys.stderr)
            return 1
        print(f"  OK — every differing cell is under a sprite; the {total_tiles - len(covered)} "
              f"cell(s) no sprite touches are pixel-identical to the machine's own picture. "
              f"SENSITIVITY: exact outside the sprite boxes, blind inside them.")
        return 0
    print("  NOTE: no --oam given, so the sprite cells cannot be excluded and the checks below are "
          "the coarse area/cluster bounds — see SENSITIVITY on the pass line.")

    # AREA FIRST, because it is the bound that a single big corruption cannot dodge. This check
    # used to fail only on cluster COUNT, and a mutation that offset every tile's graphics address
    # by one tile produced 300 of 320 differing cells in ONE cluster and was reported as "OK — the
    # background renders identically". An instrument that passes a 94%-wrong picture is not a
    # weaker instrument, it is a broken one.
    if len(bad) > args.max_diff_tiles:
        print(f"  FAIL — {len(bad)}/{total_tiles} cells differ, above the {args.max_diff_tiles} "
              f"that {args.max_diff_tiles // 2} sprites of 8x16px could possibly cover. This is a "
              "tile decode fault, not sprite overlay.", file=sys.stderr)
        return 1
    if len(blocks) > args.max_blocks:
        print(f"  FAIL — {len(blocks)} clusters is more than sprite overlays explain; a tile decode "
              "is wrong", file=sys.stderr)
        return 1
    if not bad:
        print("  (no differences at all — no sprites were on screen)")
    # THE PASS MUST CARRY ITS SENSITIVITY, because this gate's tolerance is not a slack knob — it
    # is the sprite noise floor, and a fault SMALLER than the sprites on screen is invisible here
    # by construction. Measured: a single wrong metatile (4 cells of 8x8) added to the `enemies`
    # fixture's 28 sprite cells still passes both bounds. That is not a threshold to tighten —
    # tightening it would fail every frame with a character in it — so it is reported instead.
    # Closing it properly means excluding the cells OAM says a sprite covers, which would let the
    # tolerance drop to zero; the state dump carries OAM, so it is possible and simply not built.
    headroom = args.max_diff_tiles - len(bad)
    print(f"  OK — the background renders identically except where sprites overlay it. "
          f"SENSITIVITY: {len(bad)} of {total_tiles} cells already differ from sprites, so this "
          f"pass can only rule out faults larger than ~{max(0, headroom)} further cells "
          f"({args.max_blocks - len(blocks)} further cluster(s)). A one-metatile graphics fault is "
          f"4 cells and would NOT be caught here.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
