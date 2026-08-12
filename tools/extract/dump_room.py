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

from ffa_rom import (map_arg,   # noqa: E402
    ROOM_H,
    ROOM_W,
    Rom,
    RomError,
    decode_room_tiles,
    decode_template_room,
    decode_tile,
    read_map_headers,
    read_map_rooms,
    read_metatiles,
    room_tile_stream,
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


def dx_colour(image: bytes, map_id: int, room_x: int, room_y: int):
    """(palette_rgb, attr_of_tile) for a room, from the DX image alone. None if there is no image.

    Claims C036/C037/C058: the scene id is the room number in hex, the 8 BG palettes are the 64 bytes
    at bank $10 + $4100 + pal_sel*$40, and a tile's palette index is bank $12's page (sel + $41),
    where the two selectors come from two SEPARATE tables in bank $11 (biases $61 and $41).
    Nothing here is observed from a running machine — that is the whole point, since the room being
    drawn is usually one nobody has walked to."""
    if image is None:
        return None
    # TWO tables of the same shape in bank $11: attribute page at bias $41, palette block at bias
    # $61. They agree on most maps and disagree on $08 and $0e — issue #53.
    scene = ((room_x & 0x0F) << 4) | (room_y & 0x0F)

    def selector(bias):
        return image[0x11 * 0x4000 + ((((map_id & 0x7F) + bias) << 8 | scene) - 0x4000)]

    sel = selector(0x41)
    # Two sentinels, both decompiled (claim C059): 0 means block $1f (bank $10:$405e), and $7f means
    # a value computed from LIVE [$d7d4] (bank $11:$4020), which the ROM alone cannot supply — 6
    # rooms, all on maps $02/$03/$04, get the $7f table's dominant entry $5e and are a guess.
    # Reading 0 as block 0 is what made issue #51 report 109 rooms as white-on-black.
    pal_sel = selector(0x61)
    pal_sel = 0x1F if pal_sel == 0 else (0x5E if pal_sel == 0x7F else pal_sel)
    raw = image[0x10 * 0x4000 + (0x4100 + pal_sel * 0x40 - 0x4000):][:64]
    palette = []
    for i in range(32):
        w = raw[i * 2] | (raw[i * 2 + 1] << 8)
        r, g, b = w & 0x1F, (w >> 5) & 0x1F, (w >> 10) & 0x1F
        # `(v << 3) | (v >> 2)` — SameBoy's expansion, which is what this renderer is CHECKED
        # against (check-extract.sh compares it to SameBoy's framebuffer pixel for pixel).
        #
        # It used to be `v * 255 // 31` under a comment claiming it matched src/core/gbc_correct,
        # and that was wrong twice over: gbc_correct is a channel-MIXING correction matrix used by
        # the live diorama, not an expansion, and the floor division sits one below SameBoy on most
        # values. Measured on map $09 (4,2) against the game's own screenshot: 2414 of 20480 room
        # pixels differed, every one of them by exactly 1 in each channel — (32,131,106) where the
        # game draws (33,132,107). Not visible, but it put a floor under the extract gate's
        # pixel-exactness that had nothing to do with extraction.
        expand = lambda v: (v << 3) | (v >> 2)
        palette.append((expand(r), expand(g), expand(b)))
    page = 0x12 * 0x4000 + (((sel + 0x41) << 8) - 0x4000)
    return palette, [image[page + t] & 0x07 for t in range(256)]


def render_room(rom: Rom, header, metatiles, indices: list[int], colour=None) -> list[bytes]:
    """160x128 RGB. Metatile tile order is top-left, top-right, bottom-left, bottom-right.

    `colour` is dx_colour()'s result, or None for the four DMG shades."""
    width, height = ROOM_W * 16, ROOM_H * 16
    pixels = [[0] * width for _ in range(height)]
    pal_of = [[0] * width for _ in range(height)]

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
            pal = colour[1][tile_index] if colour else 0
            for y in range(8):
                for x in range(8):
                    pixels[oy + y][ox + x] = tile[y * 8 + x]
                    pal_of[oy + y][ox + x] = pal

    rows = []
    for y, row in enumerate(pixels):
        out = bytearray()
        for x, v in enumerate(row):
            out.extend(colour[0][pal_of[y][x] * 4 + v] if colour else SHADES[v])
        rows.append(bytes(out))
    return rows


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--rom", required=True, type=pathlib.Path)
    ap.add_argument("--map", type=map_arg, help="HEX map number, e.g. 0e")
    ap.add_argument("--room", help="X,Y room coordinates within the map")
    ap.add_argument("--png", type=pathlib.Path)
    ap.add_argument("--headers", action="store_true", help="list every map header and exit")
    ap.add_argument("--entry-dir", type=lambda s: int(s, 0), default=0,
                    help="template maps only: the direction bitmask the room loader was called "
                         "with. 0 (default) is the loadMap path, where no door is left open — what "
                         "a static decode describes. A live direction leaves the door you walked "
                         "through showing the template's own metatiles (issue #43).")
    ap.add_argument("--dx-image", type=pathlib.Path,
                    help="the DX-patched image (./build/ffa --dx --dump-image ...). With it the "
                         "room is drawn in the DX colours the game would use, derived from the ROM "
                         "— no save state, no visit. Without it, four DMG shades.")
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
    # Both encodings, because refusing one of them made 11 of the 16 maps unrenderable by the only
    # CPU-side rasteriser — including every cave — and the caves are exactly where a palette or
    # placement question gets asked. `--entry-dir` is a real parameter, not a knob: it decides per
    # door whether the door-value table is consulted at all, and 0 is the loadMap path a static
    # decode describes (issue #43).
    if rooms.encoding == 0:
        stream = room_tile_stream(rom, header, rooms, rx, ry)
        indices = decode_room_tiles(rom, header.room_bank, stream, rooms.rle_size)
        how = "rle"
    else:
        indices = decode_template_room(rom, header, rooms, rx, ry, args.entry_dir)
        how = f"template, entry_dir={args.entry_dir:#04x}"

    print(
        f"map {args.map:#04x} room ({rx},{ry})  grid {rooms.width}x{rooms.height}  "
        f"rle {rooms.rle_size}  enc {rooms.encoding} ({how})  "
        f"metatiles {header.metatile_count}  gfx {header.gfx_bank:02x}:{header.gfx_addr:04x}"
    )
    for y in range(ROOM_H):
        print("  " + " ".join(f"{v:02x}" for v in indices[y * ROOM_W : (y + 1) * ROOM_W]))

    if args.png:
        metatiles = read_metatiles(rom, header)
        colour = None
        if args.dx_image:
            if not args.dx_image.exists():
                print(f"error: no DX image at {args.dx_image} — RENDERED NOTHING", file=sys.stderr)
                return 1
            colour = dx_colour(args.dx_image.read_bytes(), args.map, rx, ry)
        write_png(args.png, render_room(rom, header, metatiles, indices, colour),
                  ROOM_W * 16, ROOM_H * 16)
        print(f"wrote {args.png}")
    return 0


MAP_BANK = 0x08

if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
