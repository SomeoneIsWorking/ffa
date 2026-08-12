#!/usr/bin/env python3
"""Render representative rooms across every map into ONE picture, from the ROM alone.

    tools/extract/contact_sheet.py --out scratch/screenshots/sheet.png
    tools/extract/contact_sheet.py --per-map 2 --pick varied

WHY THIS EXISTS. Checking the world by eye used to mean the GPU diorama, one room per run, and the
sweep that did it (claim C056) had its colour findings voided when the palette derivation was
corrected (issue #53) — 872 of 1100 rooms changed palette. Re-running it needed a GPU. This does the
same job on the CPU: `dump_room` now draws both room encodings and derives DX colour correctly, so
a whole-world contact sheet is a few seconds of Python and no graphics driver.

WHAT IT IS AND IS NOT. This is the ROOM as the ROM stores it: terrain, in the colours the game
programmes for that scene. It is NOT the diorama — no heights, no models, no sprites — so it
verifies EXTRACTION and COLOUR, not placement. A shape defect will not show up here.

It reports what it could not draw rather than silently leaving gaps, and refuses outright if the
ROM is missing."""
from __future__ import annotations

import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from dump_room import dx_colour, render_room, write_png                       # noqa: E402
from ffa_rom import (ROOM_H, ROOM_W, RomError, decode_room_tiles,            # noqa: E402
                     decode_template_room, read_map_headers, read_map_rooms,
                     read_metatiles, resolve_rom, room_tile_stream)

# A room is 10x8 METATILES of 16px = 160x128, which is also the Game Boy screen. Getting this
# wrong wrote a PNG whose header said 1920x1536 over 1408 rows of data — malformed, and no error:
# bytearray slice assignment RESIZES on a length mismatch instead of complaining. Hence the
# explicit check below.
ROOM_PX_W, ROOM_PX_H = ROOM_W * 16, ROOM_H * 16


def room_grid(rom, header, rooms, rx, ry):
    if rooms.encoding == 0:
        return decode_room_tiles(rom, header.room_bank,
                                 room_tile_stream(rom, header, rooms, rx, ry), rooms.rle_size)
    return decode_template_room(rom, header, rooms, rx, ry, 0)


def pick_rooms(rom, header, rooms, n, how):
    """The n rooms of this map with the most distinct metatiles (`varied`) or the fewest (`uniform`).

    Two different blind spots: a varied room exercises many tiles at once, a uniform one is where a
    single badly-drawn tile fills the screen and is therefore where it is most visible. Both are
    offered because C056 needed two sweeps to cover them."""
    scored, failed = [], 0
    for ry in range(rooms.height):
        for rx in range(rooms.width):
            try:
                scored.append((len(set(room_grid(rom, header, rooms, rx, ry))), rx, ry))
            except (RomError, IndexError, ValueError):
                failed += 1
    scored.sort(reverse=(how == "varied"))
    return [(rx, ry) for _, rx, ry in scored[:n]], failed, len(scored)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None)
    ap.add_argument("--out", default="scratch/screenshots/contact-sheet.png", type=pathlib.Path)
    ap.add_argument("--per-map", type=int, default=2)
    ap.add_argument("--pick", choices=("varied", "uniform"), default="varied")
    ap.add_argument("--cols", type=int, default=0,
                    help="rooms per row in the sheet (default: one row per map). The layout is "
                         "independent of --per-map; a 2-wide 4096px strip is unreadable.")
    args = ap.parse_args()

    try:
        rom, src, _ = resolve_rom(args.rom)
    except (RomError, FileNotFoundError) as e:
        print(f"error: {e} — RENDERED NOTHING", file=sys.stderr)
        return 2
    image = bytes(rom.data)
    headers = read_map_headers(rom)

    cells, notes, total_failed, total_scanned = [], [], 0, 0
    for h in headers:
        rooms = read_map_rooms(rom, h)
        picks, failed, scanned = pick_rooms(rom, h, rooms, args.per_map, args.pick)
        total_failed += failed
        total_scanned += scanned
        for rx, ry in picks:
            try:
                grid = room_grid(rom, h, rooms, rx, ry)
                rgb = render_room(rom, h, read_metatiles(rom, h), grid, dx_colour(image, h.index, rx, ry))
                cells.append((h.index, rx, ry, rgb))
            except (RomError, IndexError, ValueError) as e:
                notes.append(f"map ${h.index:02x} ({rx},{ry}): {e}")

    if not cells:
        print("error: every room failed to render — REPORTING NOTHING RATHER THAN AN EMPTY SHEET",
              file=sys.stderr)
        return 2

    cols = args.cols or args.per_map
    rowsn = (len(cells) + cols - 1) // cols
    W, H = cols * ROOM_PX_W, rowsn * ROOM_PX_H
    canvas = [bytearray(b"\x20" * (W * 3)) for _ in range(H)]
    for i, (m, rx, ry, rgb) in enumerate(cells):
        # REFUSE on a shape mismatch rather than writing a corrupt PNG. A bytearray slice
        # assignment resizes silently when the lengths differ, so without this the sheet comes out
        # malformed and the tool reports success.
        if len(rgb) != ROOM_PX_H or any(len(r) != ROOM_PX_W * 3 for r in rgb):
            print(f"error: map ${m:02x} ({rx},{ry}) rendered {len(rgb)} rows of "
                  f"{len(rgb[0]) if rgb else 0} bytes, expected {ROOM_PX_H} of {ROOM_PX_W * 3} — "
                  f"WROTE NOTHING", file=sys.stderr)
            return 2
        ox, oy = (i % cols) * ROOM_PX_W, (i // cols) * ROOM_PX_H
        for y, row in enumerate(rgb):
            canvas[oy + y][ox * 3:(ox + ROOM_PX_W) * 3] = row
    write_png(args.out, [bytes(r) for r in canvas], W, H)

    print(f"wrote {args.out}  —  {len(cells)} room(s), {cols}x{rowsn} grid, {W}x{H}px, "
          f"picked by MOST distinct metatiles" if args.pick == "varied"
          else f"wrote {args.out}  —  {len(cells)} rooms, picked by FEWEST distinct metatiles")
    print(f"  rooms scanned while picking: {total_scanned}, decode failures: {total_failed}")
    print(f"  maps represented: {len(set(c[0] for c in cells))} of {len(headers)}")
    for i, (m, rx, ry, _) in enumerate(cells):
        if i % cols == 0:
            print("  row {:2d}: ".format(i // cols), end="")
        print(f"map ${m:02x} ({rx},{ry})   ", end="")
        if i % cols == cols - 1:
            print()
    if i % cols != cols - 1:
        print()
    for n in notes:
        print(f"  COULD NOT RENDER {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
