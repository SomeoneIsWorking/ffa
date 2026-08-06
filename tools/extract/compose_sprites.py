#!/usr/bin/env python3
"""Rebuild each on-screen character's sprite from live OAM + VRAM.

This is how the HD-2D renderer will get character pixels, and it is worth stating why rather than
extracting sprites from the ROM. A metasprite entry's tile numbers are VRAM SLOTS, not ROM offsets:
the game uploads an NPC's 128-byte sheet to whichever slot is free and the metasprite refers to that.
Resolving those statically would mean reproducing the upload logic. OAM already holds the answer the
game itself computed, so the renderer reads it.

The world is the opposite case — maps and tilesets are static and get extracted — so the split is:
geometry from the ROM, characters from the live machine.

    ffa --headless --load-state s --frames 2 --dump-oam o.bin --dump-vram v.bin
    tools/extract/compose_sprites.py --oam o.bin --vram v.bin --out scratch/sprites
"""

from __future__ import annotations

import argparse
import pathlib
import sys
import zlib

SHADES = [(0xFF, 0xFF, 0xFF), (0xAA, 0xAA, 0xAA), (0x55, 0x55, 0x55), (0x00, 0x00, 0x00)]
TRANSPARENT = (0xFF, 0x00, 0xFF)   # colour 0 is transparent for sprites; flag it loudly


def write_png(path: pathlib.Path, rows: list[bytes], w: int, h: int) -> None:
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        body = tag + payload
        return len(payload).to_bytes(4, "big") + body + (zlib.crc32(body) & 0xFFFFFFFF).to_bytes(4, "big")

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", w.to_bytes(4, "big") + h.to_bytes(4, "big") + bytes([8, 2, 0, 0, 0]))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def tile_pixels(vram: bytes, index: int) -> list[int]:
    """8x8 colour indices for a VRAM tile. Sprites always address the $8000 block."""
    base = index * 16
    px = []
    for y in range(8):
        lo, hi = vram[base + y * 2], vram[base + y * 2 + 1]
        for x in range(8):
            bit = 7 - x
            px.append(((lo >> bit) & 1) | (((hi >> bit) & 1) << 1))
    return px


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--oam", required=True, type=pathlib.Path)
    ap.add_argument("--vram", required=True, type=pathlib.Path)
    ap.add_argument("--out", required=True, type=pathlib.Path)
    ap.add_argument("--tall", action="store_true", default=True,
                    help="8x16 sprite mode (FFA uses it; tile index low bit is ignored)")
    args = ap.parse_args()

    for p in (args.oam, args.vram):
        if not p.exists():
            print(f"error: {p} does not exist — COMPOSED NOTHING", file=sys.stderr)
            return 1

    oam = args.oam.read_bytes()
    vram = args.vram.read_bytes()
    if len(oam) != 160:
        print(f"error: OAM is {len(oam)} bytes, expected 160", file=sys.stderr)
        return 1
    if len(vram) < 0x1800:
        print(f"error: VRAM is {len(vram)} bytes, expected at least 6144", file=sys.stderr)
        return 1

    height = 16 if args.tall else 8
    # Group sprites into characters by proximity: a 16x16 character is 2 OAM entries side by side.
    entries = []
    for i in range(40):
        y, x, tile, attr = oam[i * 4], oam[i * 4 + 1], oam[i * 4 + 2], oam[i * 4 + 3]
        if y == 0 or y >= 160:
            continue                       # parked offscreen
        entries.append((i, x - 8, y - 16, tile, attr))

    if not entries:
        print("no visible sprites in this OAM — COMPOSED NOTHING (was the machine mid-transition?)",
              file=sys.stderr)
        return 1

    groups: list[list] = []
    for e in sorted(entries, key=lambda t: (t[2], t[1])):
        for g in groups:
            if any(abs(e[1] - o[1]) <= 8 and abs(e[2] - o[2]) <= height for o in g):
                g.append(e)
                break
        else:
            groups.append([e])

    args.out.mkdir(parents=True, exist_ok=True)
    for n, g in enumerate(groups):
        x0 = min(e[1] for e in g)
        y0 = min(e[2] for e in g)
        w = max(e[1] + 8 for e in g) - x0
        h = max(e[2] + height for e in g) - y0
        canvas = [[None] * w for _ in range(h)]

        for _, sx, sy, tile, attr in g:
            flip_x, flip_y = bool(attr & 0x20), bool(attr & 0x40)
            base = tile & 0xFE if height == 16 else tile
            for half in range(height // 8):
                px = tile_pixels(vram, base + half)
                for yy in range(8):
                    for xx in range(8):
                        v = px[yy * 8 + xx]
                        if v == 0:
                            continue        # transparent
                        ty = half * 8 + yy
                        oy = (height - 1 - ty) if flip_y else ty
                        ox = (7 - xx) if flip_x else xx
                        cy, cx = sy - y0 + oy, sx - x0 + ox
                        if 0 <= cy < h and 0 <= cx < w:
                            canvas[cy][cx] = v

        rows = []
        for row in canvas:
            out = bytearray()
            for v in row:
                out.extend(TRANSPARENT if v is None else SHADES[v])
            rows.append(bytes(out))
        path = args.out / f"sprite{n:02d}_{x0}x{y0}_{w}x{h}.png"
        write_png(path, rows, w, h)
        print(f"  {path.name}: {len(g)} OAM entr{'y' if len(g)==1 else 'ies'} at screen ({x0},{y0})")

    print(f"composed {len(groups)} character(s) from {len(entries)} visible OAM entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
