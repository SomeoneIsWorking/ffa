#!/usr/bin/env python3
"""Work out which colour palette the DX patch gives each metatile.

The HD-2D materials need per-metatile colour, but the DX hack does not store one: it stores a CGB
palette index per 8x8 BG tile, in VRAM bank 1's attribute map, and the palettes themselves in CGB
palette RAM. This joins the three live sources —

    wRoomTiles        which metatile is in each of the room's 10x8 cells   (--dump-state)
    VRAM bank 1       the palette index for each 8x8 BG tile               (--dump-vram)
    CGB palette RAM   the four RGB colours of each palette                 (--dump-palettes)

— into `metatile -> palette -> colours`, per map.

Requires scroll (0,0): otherwise the BG map is a scrolled window and cell (cx,cy) does not sit at
tile (cx*2, cy*2). The check is enforced, not assumed.

A metatile that appears under two different palettes is REPORTED, not averaged away — that means
colour genuinely depends on context and a single per-metatile colour would be a lie.
"""

from __future__ import annotations

import argparse
import collections
import pathlib
import re
import sys

ROOM_W, ROOM_H = 10, 8


def parse_state(text: str):
    m = re.search(r"room: map \$([0-9a-f]{2}) at \((\d+),(\d+)\)", text)
    if not m:
        raise SystemExit("error: no 'room: map' line — did --dump-state run?")
    grid = [
        [int(v, 16) for v in row.split()]
        for row in re.findall(r"\[state\]\s+((?:[0-9a-f]{2} ){10})", text)
    ][:ROOM_H]
    if len(grid) < ROOM_H:
        raise SystemExit(f"error: {len(grid)} tile rows in the state dump, expected {ROOM_H}")
    def reg(name):
        r = re.search(rf"{name}\s+\$[0-9a-f]+ = \$([0-9a-f]{{2}})", text)
        return int(r.group(1), 16) if r else None
    return (int(m.group(1), 16), int(m.group(2)), int(m.group(3)),
            [v for row in grid for v in row], reg("wVideoLCDC"), reg("wVideoSCX"), reg("wVideoSCY"))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--state-dump", required=True, type=pathlib.Path)
    ap.add_argument("--vram", required=True, type=pathlib.Path)
    ap.add_argument("--palettes", required=True, type=pathlib.Path)
    args = ap.parse_args()

    for p in (args.state_dump, args.vram, args.palettes):
        if not p.exists():
            print(f"error: {p} does not exist — RESOLVED NOTHING", file=sys.stderr)
            return 1

    map_id, rx, ry, grid, lcdc, scx, scy = parse_state(args.state_dump.read_text())
    vram = args.vram.read_bytes()
    if len(vram) < 0x4000:
        print(f"error: VRAM is {len(vram)} bytes — this is a DMG dump, so there are NO CGB tile "
              "attributes to read (use --dx)", file=sys.stderr)
        return 1
    if (scx, scy) != (0, 0):
        print(f"error: scroll is ({scx},{scy}); the BG map is a scrolled window and cells do not "
              "line up with tiles. RESOLVED NOTHING.", file=sys.stderr)
        return 1

    # LCDC bit 3 selects which of the two BG maps is live.
    map_base = 0x1C00 if (lcdc is not None and lcdc & 0x08) else 0x1800
    bank1 = vram[0x2000:]

    palettes = collections.defaultdict(dict)
    for line in args.palettes.read_text().splitlines():
        if line.startswith("#"):
            continue
        kind, pal, col, r, g, b = line.split()
        if kind == "bg":
            palettes[int(pal)][int(col)] = (int(r), int(g), int(b))

    # Each 16x16 metatile covers a 2x2 block of 8x8 BG tiles.
    seen = collections.defaultdict(collections.Counter)
    for cy in range(ROOM_H):
        for cx in range(ROOM_W):
            mt = grid[cy * ROOM_W + cx]
            for dy in range(2):
                for dx in range(2):
                    tx, ty = cx * 2 + dx, cy * 2 + dy
                    attr = bank1[map_base + ty * 32 + tx]
                    seen[mt][attr & 0x07] += 1

    print(f"map ${map_id:02x} room ({rx},{ry})  BG map {'$9c00' if map_base == 0x1C00 else '$9800'}"
          f"  scroll (0,0)")
    print(f"{'metatile':>9} {'palette':>8} {'tiles':>6}   colours (5-bit RGB)")
    conflicts = 0
    for mt in sorted(seen):
        pals = seen[mt]
        best, n = pals.most_common(1)[0]
        cols = " ".join(f"({c[0]:2},{c[1]:2},{c[2]:2})" for _, c in sorted(palettes[best].items()))
        flag = ""
        if len(pals) > 1:
            conflicts += 1
            flag = f"   <-- ALSO under palette(s) {sorted(k for k in pals if k != best)}"
        print(f"{mt:#09x} {best:8} {n:6}   {cols}{flag}")

    print(f"\n{len(seen)} distinct metatile(s) in this room, {conflicts} appearing under more than "
          "one palette")
    if conflicts:
        print("Metatiles under several palettes mean colour is CONTEXTUAL here — a single "
              "per-metatile colour would be wrong for some placements.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
