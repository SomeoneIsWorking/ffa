#!/usr/bin/env python3
"""Render representative rooms or one connected map region, from the ROM alone.

    tools/extract/contact_sheet.py --out scratch/screenshots/sheet.png
    tools/extract/contact_sheet.py --per-map 2 --pick varied
    tools/extract/contact_sheet.py --map 00 --center 7,4 --radius 1 --out scratch/map.png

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
from ffa_rom import (ROOM_H, ROOM_W, RomError, decode_room_tiles, map_arg,   # noqa: E402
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


def point_arg(text: str) -> tuple[int, int]:
    try:
        parts = text.split(",")
        if len(parts) != 2:
            raise ValueError
        point = tuple(int(part) for part in parts)
    except ValueError:
        raise argparse.ArgumentTypeError(f"expected X,Y in decimal, got {text!r}") from None
    if point[0] < 0 or point[1] < 0:
        raise argparse.ArgumentTypeError(f"room coordinates must be non-negative, got {text!r}")
    return point


def connected_bounds(width: int, height: int, center: tuple[int, int] | None,
                     radius: int | None) -> tuple[int, int, int, int]:
    """Inclusive-exclusive room bounds for a full map or a square centered region."""
    if center is None:
        if radius is not None:
            raise ValueError("--radius requires --center")
        return 0, 0, width, height
    if radius is None:
        radius = 1
    if radius < 0:
        raise ValueError("--radius must be non-negative")
    x0, y0 = center[0] - radius, center[1] - radius
    x1, y1 = center[0] + radius + 1, center[1] + radius + 1
    if x0 < 0 or y0 < 0 or x1 > width or y1 > height:
        raise ValueError(f"room ({center[0]},{center[1]}) radius {radius} reaches outside the "
                         f"{width}x{height} map")
    return x0, y0, x1, y1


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


def compose(cells, cols: int, rows: int) -> list[bytes]:
    if cols <= 0 or rows <= 0 or len(cells) > cols * rows:
        raise ValueError(f"cannot place {len(cells)} rooms in a {cols}x{rows} image")
    width, height = cols * ROOM_PX_W, rows * ROOM_PX_H
    canvas = [bytearray(b"\x20" * (width * 3)) for _ in range(height)]
    for i, (map_id, room_x, room_y, rgb) in enumerate(cells):
        # REFUSE on a shape mismatch rather than writing a corrupt PNG. A bytearray slice
        # assignment resizes silently when the lengths differ, so without this the sheet comes out
        # malformed and the tool reports success.
        if len(rgb) != ROOM_PX_H or any(len(row) != ROOM_PX_W * 3 for row in rgb):
            raise ValueError(f"map ${map_id:02x} ({room_x},{room_y}) rendered {len(rgb)} rows of "
                             f"{len(rgb[0]) if rgb else 0} bytes, expected {ROOM_PX_H} of "
                             f"{ROOM_PX_W * 3}")
        ox, oy = (i % cols) * ROOM_PX_W, (i // cols) * ROOM_PX_H
        for y, row in enumerate(rgb):
            canvas[oy + y][ox * 3:(ox + ROOM_PX_W) * 3] = row
    return [bytes(row) for row in canvas]


def selftest() -> None:
    assert point_arg("7,4") == (7, 4)
    assert connected_bounds(16, 16, None, None) == (0, 0, 16, 16)
    assert connected_bounds(16, 16, (7, 4), 1) == (6, 3, 9, 6)
    left = [bytes((1, 2, 3)) * ROOM_PX_W for _ in range(ROOM_PX_H)]
    right = [bytes((4, 5, 6)) * ROOM_PX_W for _ in range(ROOM_PX_H)]
    joined = compose([(0, 0, 0, left), (0, 1, 0, right)], 2, 1)
    assert len(joined) == ROOM_PX_H and len(joined[0]) == ROOM_PX_W * 2 * 3
    assert joined[0][ROOM_PX_W * 3 - 3:ROOM_PX_W * 3] == bytes((1, 2, 3))
    assert joined[0][ROOM_PX_W * 3:ROOM_PX_W * 3 + 3] == bytes((4, 5, 6))
    rejected = 0
    for center, radius in ((None, 1), ((0, 0), 1), ((7, 4), -1)):
        try:
            connected_bounds(16, 16, center, radius)
        except ValueError:
            rejected += 1
    assert rejected == 3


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
    ap.add_argument("--map", type=map_arg,
                    help="draw this whole map as one connected image (hex, e.g. 00 or 0e)")
    ap.add_argument("--center", type=point_arg,
                    help="with --map, crop around decimal room X,Y (default radius: 1)")
    ap.add_argument("--radius", type=int,
                    help="room radius around --center; 1 produces a 3x3 region")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()

    if args.selftest:
        selftest()
        print("selftest: connected bounds accepted full-map and centered 3x3 regions, adjacent "
              "room pixels preserved both sides of a seam, and missing, negative, and out-of-map "
              "bounds were rejected (9/9 checks passed)")
        return 0
    if args.center is not None and args.map is None:
        ap.error("--center requires --map")
    if args.radius is not None and args.center is None:
        ap.error("--radius requires --center")
    if args.map is not None and (args.per_map != 2 or args.pick != "varied" or args.cols != 0):
        ap.error("--per-map, --pick, and --cols apply only to representative contact sheets")

    try:
        rom, src, note = resolve_rom(args.rom)
    except (RomError, FileNotFoundError) as e:
        print(f"error: {e} — RENDERED NOTHING", file=sys.stderr)
        return 2
    image = bytes(rom.data)
    headers = read_map_headers(rom)

    if args.map is not None:
        header = headers[args.map]
        rooms = read_map_rooms(rom, header)
        try:
            x0, y0, x1, y1 = connected_bounds(rooms.width, rooms.height, args.center, args.radius)
            metatiles = read_metatiles(rom, header)
            cells = []
            for room_y in range(y0, y1):
                for room_x in range(x0, x1):
                    grid = room_grid(rom, header, rooms, room_x, room_y)
                    rgb = render_room(rom, header, metatiles, grid,
                                      dx_colour(image, header.index, room_x, room_y))
                    cells.append((header.index, room_x, room_y, rgb))
            cols, rows = x1 - x0, y1 - y0
            canvas = compose(cells, cols, rows)
        except (RomError, IndexError, ValueError) as e:
            print(f"error: connected map ${args.map:02x}: {e} — WROTE NOTHING", file=sys.stderr)
            return 2
        write_png(args.out, canvas, cols * ROOM_PX_W, rows * ROOM_PX_H)
        print(f"wrote {args.out} — connected map ${args.map:02x} rooms "
              f"({x0},{y0})..({x1 - 1},{y1 - 1}), {len(cells)}/{cols * rows} decoded, "
              f"{cols}x{rows} rooms, {cols * ROOM_PX_W}x{rows * ROOM_PX_H}px")
        if note:
            print(f"  WARNING: {note}")
        return 0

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
    try:
        canvas = compose(cells, cols, rowsn)
    except ValueError as e:
        print(f"error: {e} — WROTE NOTHING", file=sys.stderr)
        return 2
    write_png(args.out, canvas, W, H)

    print(f"wrote {args.out}  —  {len(cells)} room(s), {cols}x{rowsn} grid, {W}x{H}px, "
          f"picked by MOST distinct metatiles" if args.pick == "varied"
          else f"wrote {args.out}  —  {len(cells)} rooms, picked by FEWEST distinct metatiles")
    print(f"  rooms scanned while picking: {total_scanned}, decode failures: {total_failed}")
    print(f"  maps represented: {len(set(c[0] for c in cells))} of {len(headers)}")
    if note:
        print(f"  WARNING: {note}")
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
