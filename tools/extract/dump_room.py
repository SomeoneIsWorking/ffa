#!/usr/bin/env python3
"""Decode a room's metatile grid straight from the ROM, and optionally render it.

This exists to be CHECKED, not believed. The game loads the current room's 80 metatile indices into
wRoomTiles ($c350); `ffa --dump-state` prints that copy. If this tool's output for the same room is
byte-identical, then the ROM decode and the game's own loader agree — two independent paths — and
the map format is genuinely understood rather than plausibly parsed.

    tools/extract/dump_room.py --rom <path> --map 0 --room 6,6
    tools/extract/dump_room.py --rom <path> --map 0 --room 6,6 --png scratch/room.png
"""

from __future__ import annotations

import argparse
import pathlib
import sys
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (  # noqa: E402
    ROOM_H,
    ROOM_W,
    Rom,
    RomError,
    decode_room_tiles,
    decode_tile,
    read_map_headers,
    read_map_rooms,
    read_metatiles,
)

# The four DMG shades, darkest last, as the reference picture renders them.
SHADES = [(0xFF, 0xFF, 0xFF), (0xAA, 0xAA, 0xAA), (0x55, 0x55, 0x55), (0x00, 0x00, 0x00)]


def write_png(path: pathlib.Path, rgb_rows: list[bytes], width: int, height: int) -> None:
    raw = b"".join(b"\x00" + row for row in rgb_rows)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        body = tag + payload
        return (
            len(payload).to_bytes(4, "big") + body + (zlib.crc32(body) & 0xFFFFFFFF).to_bytes(4, "big")
        )

    ihdr = width.to_bytes(4, "big") + height.to_bytes(4, "big") + bytes([8, 2, 0, 0, 0])
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def render_room(rom: Rom, header, metatiles, indices: list[int]) -> list[bytes]:
    """160x128 RGB. Metatile tile order is top-left, top-right, bottom-left, bottom-right."""
    width, height = ROOM_W * 16, ROOM_H * 16
    pixels = [[0] * width for _ in range(height)]

    for cell, mt_index in enumerate(indices):
        if mt_index >= len(metatiles):
            raise RomError(
                f"cell {cell} references metatile {mt_index:#04x} but this map defines only "
                f"{len(metatiles)} — the metatile table or its count is wrong"
            )
        mt = metatiles[mt_index]
        cx, cy = (cell % ROOM_W) * 16, (cell // ROOM_W) * 16
        for quad, tile_index in enumerate(mt.tiles):
            tile = decode_tile(rom, header.gfx_bank, header.gfx_addr + tile_index * 16)
            ox, oy = cx + (quad % 2) * 8, cy + (quad // 2) * 8
            for y in range(8):
                for x in range(8):
                    pixels[oy + y][ox + x] = tile[y * 8 + x]

    rows = []
    for row in pixels:
        out = bytearray()
        for v in row:
            out.extend(SHADES[v])
        rows.append(bytes(out))
    return rows


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--rom", required=True, type=pathlib.Path)
    ap.add_argument("--map", type=lambda s: int(s, 0))
    ap.add_argument("--room", help="X,Y room coordinates within the map")
    ap.add_argument("--png", type=pathlib.Path)
    ap.add_argument("--headers", action="store_true", help="list every map header and exit")
    args = ap.parse_args()

    if not args.rom.exists():
        print(f"error: no ROM at {args.rom} — extracted NOTHING", file=sys.stderr)
        return 1

    rom = Rom(args.rom.read_bytes())
    headers = read_map_headers(rom)

    if args.headers:
        print(f"{'map':>4} {'gfx':>10} {'metatiles':>12} {'count':>6} {'rooms':>10} {'grid':>8} {'rle':>4} {'enc':>4}")
        for h in headers:
            r = read_map_rooms(rom, h)
            print(
                f"{h.index:#04x} {h.gfx_bank:02x}:{h.gfx_addr:04x} "
                f"  {MAP_BANK:02x}:{h.metatile_addr:04x} {h.metatile_count:6} "
                f"  {h.room_bank:02x}:{h.room_addr:04x} {r.width:3}x{r.height:<4} {r.rle_size:4} {r.encoding:4}"
            )
        return 0

    if args.map is None or args.room is None:
        print("error: --map and --room are required unless --headers is given", file=sys.stderr)
        return 1

    rx, ry = (int(v, 0) for v in args.room.split(","))
    header = headers[args.map]
    rooms = read_map_rooms(rom, header)
    if not (0 <= rx < rooms.width and 0 <= ry < rooms.height):
        print(
            f"error: room ({rx},{ry}) is outside map {args.map:#04x}'s {rooms.width}x{rooms.height} grid",
            file=sys.stderr,
        )
        return 1
    if rooms.encoding != 0:
        print(
            f"error: map {args.map:#04x} uses encoding {rooms.encoding} (template), which is NOT "
            "decoded yet — refusing rather than emitting a wrong grid",
            file=sys.stderr,
        )
        return 1

    room_index = ry * rooms.width + rx
    indices = decode_room_tiles(rom, header.room_bank, rooms.tile_ptrs[room_index], rooms.rle_size)

    print(
        f"map {args.map:#04x} room ({rx},{ry})  grid {rooms.width}x{rooms.height}  "
        f"rle {rooms.rle_size}  metatiles {header.metatile_count}  "
        f"gfx {header.gfx_bank:02x}:{header.gfx_addr:04x}"
    )
    for y in range(ROOM_H):
        print("  " + " ".join(f"{v:02x}" for v in indices[y * ROOM_W : (y + 1) * ROOM_W]))

    if args.png:
        metatiles = read_metatiles(rom, header)
        write_png(args.png, render_room(rom, header, metatiles, indices), ROOM_W * 16, ROOM_H * 16)
        print(f"wrote {args.png}")
    return 0


MAP_BANK = 0x08

if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
