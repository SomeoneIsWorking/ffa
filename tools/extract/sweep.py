#!/usr/bin/env python3
"""Decode every room of every map and report coverage — including what is suspicious.

This is a REACH report, not a correctness proof. It says how much of the world this pipeline can
decode without erroring; it cannot say the result is right. Only scripts/check-extract.sh does that,
by comparing against the running game, and it can only do so for rooms a fixture actually visits.

The out-of-range column is the honest part. A metatile index at or beyond a map's table size reads
into the NEXT tileset's table (they are contiguous in bank 08), which is either something the game
genuinely does or a sign this decoder drifts on those rooms. Until a fixture visits a templated map,
that question is open, and printing the number is how it stays visible.
"""

from __future__ import annotations

import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (  # noqa: E402
    ROOM_TILES,
    Rom,
    RomError,
    decode_room_tiles,
    read_map_headers,
    read_map_rooms,
    room_tile_stream,
    decode_template_room,
)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", required=True, type=pathlib.Path)
    ap.add_argument("--fail-on-error", action="store_true",
                    help="exit non-zero if any room fails to decode")
    args = ap.parse_args()

    if not args.rom.exists():
        print(f"error: no ROM at {args.rom} — swept NOTHING", file=sys.stderr)
        return 1

    rom = Rom(args.rom.read_bytes())
    headers = read_map_headers(rom)

    print(f"{'map':>4} {'enc':>4} {'grid':>8} {'rooms':>6} {'decoded':>8} {'cells>table':>12} {'errors':>7}")
    tot_rooms = tot_ok = tot_err = tot_over = tot_cells = 0
    for h in headers:
        rooms = read_map_rooms(rom, h)
        n = rooms.width * rooms.height
        ok = err = over = cells = 0
        for ry in range(rooms.height):
            for rx in range(rooms.width):
                try:
                    if rooms.encoding != 0:
                        idx, _ = decode_template_room(rom, h, rooms, rx, ry)
                    else:
                        idx = decode_room_tiles(
                            rom, h.room_bank, room_tile_stream(rom, h, rooms, rx, ry), rooms.rle_size
                        )
                except RomError:
                    err += 1
                    continue  # template maps land here: refused, not silently approximated
                ok += 1
                cells += len(idx)
                over += sum(1 for v in idx if v >= h.metatile_count)
        label = "RLE" if rooms.encoding == 0 else "tmpl"
        print(
            f"{h.index:#04x} {label:>4} {rooms.width:3}x{rooms.height:<4} {n:6} {ok:8} "
            f"{over:12} {err:7}"
        )
        tot_rooms += n
        tot_ok += ok
        tot_err += err
        tot_over += over
        tot_cells += cells

    print(
        f"\n{tot_ok}/{tot_rooms} rooms decoded ({tot_err} errors); "
        f"{tot_over}/{tot_cells} cells ({100 * tot_over / max(tot_cells, 1):.1f}%) index past their "
        "map's metatile table"
    )
    print(
        "NOTE: RLE rooms are exact where checked (7/7 harvested rooms at 80/80). TEMPLATE rooms are "
        "INCOMPLETE: measured 74/80 on three real rooms, the missing 6 being door cells whose "
        "placement pass is not implemented. Do not treat a template room as finished data."
    )
    if args.fail_on_error and tot_err:
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
