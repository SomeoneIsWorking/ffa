#!/usr/bin/env python3
"""What the world database actually covers, and where to walk next.

    python3 tools/coverage.py --rom "$FFA_ROM"
    python3 tools/coverage.py --rom "$FFA_ROM" --map 0d      # one map, cell by cell
    python3 tools/coverage.py --rom "$FFA_ROM" --check       # exit non-zero on a mismatch

Walking a room in `./scripts/explore.sh` writes it to scratch/harvest/: the map, the room
coordinates, the 80 metatile indices the game loaded, and — on the DX image — the BG palette each
cell is drawn with. This reads all of that back and answers three questions the harvest alone
cannot:

  1. DOES THE ROM DECODE AGREE with what the game loaded, per room, with a denominator. This is the
     extraction gate applied to every room anyone has ever walked into, rather than to the two in
     the fixtures.

  2. DOES THE DX IMAGE LAY OUT ROOMS THE SAME as the base ROM. The DX patch edits metatile tables,
     so it is not obvious that a room's metatile INDICES are unchanged — and every authored
     placement in data/diorama/shapes.txt is keyed by index. If they ever diverge, the placement
     file silently means something different on DX.

  3. WHERE IS THE COVERAGE THIN. Per map: rooms harvested out of rooms that exist, whether they are
     on the coloured image, and how many of their metatiles have an authored 3D placement.

Nothing here is inferred from a room nobody has visited: an unharvested room is reported as
unknown, never as agreeing.
"""

from __future__ import annotations

import argparse
import collections
import glob
import os
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "extract"))

from ffa_rom import (  # noqa: E402
    ROOM_TILES,
    Rom,
    RomError,
    decode_room_tiles,
    decode_template_room,
    read_map_headers,
    read_map_rooms,
    room_tile_stream,
)

HARVEST_DIR = "scratch/harvest"
SHAPES = "data/diorama/shapes.txt"


class Harvested:
    """One room as the running game loaded it."""

    def __init__(self, map_id, rx, ry, tiles, palettes, source, dx):
        self.map_id, self.rx, self.ry = map_id, rx, ry
        self.tiles, self.palettes = tiles, palettes
        self.source, self.dx = source, dx
        self.colours = None      # 32 rrggbb of the scene, when the harvest recorded them


def read_harvest(directory):
    """Every distinct room across every harvest file. Later files win; a room seen on BOTH images
    is kept twice, because agreeing with itself is not the question."""
    rooms = {}
    files = sorted(glob.glob(os.path.join(directory, "*.txt")))
    for path in files:
        dx = os.path.basename(path).startswith("dx")
        for line in open(path):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            body, _, rest = line.partition("|")
            pal, _, rgb = rest.partition("|")
            parts = body.split()
            if len(parts) < 3 + ROOM_TILES:
                continue
            map_id, rx, ry = (int(x, 16) for x in parts[:3])
            tiles = [int(x, 16) for x in parts[3:3 + ROOM_TILES]]
            # THE CORPUS HAS TWO SHAPES AND THIS ASSUMED ONE. A row may carry
            # `tiles | palettes | colours` OR just `tiles | colours` — the palette column is only
            # written for rooms sampled where the BG tilemap could be read, so older files and any
            # room harvested before that was possible have two fields, not three. Reading the
            # second field as palettes then crashed on '1eb31e' with a ValueError, which took the
            # whole tool down and made claim C024 unverifiable rather than degrading gracefully.
            # Palette indices are single decimal digits 0-7; colours are 6-hex-digit rrggbb, so the
            # two are told apart by shape rather than by position.
            def _looks_like_palettes(field):
                toks = field.split()
                return bool(toks) and all(len(t) <= 1 and t.isdigit() for t in toks)

            if not rgb.strip() and pal.strip() and not _looks_like_palettes(pal):
                pal, rgb = "", pal          # two-field row: that was the colours
            palettes = [int(x) for x in pal.split()] if pal.strip() else None
            try:
                colours = [int(x, 16) for x in rgb.split()] if rgb.strip() else None
            except ValueError:
                colours = None              # unreadable colour field: no colours, not a crash
            room = Harvested(map_id, rx, ry, tiles, palettes, path, dx)
            room.colours = colours
            rooms[(map_id, rx, ry, dx)] = room
    return rooms, files


def decode(rom, headers, map_id, rx, ry):
    header = headers[map_id]
    rooms = read_map_rooms(rom, header)
    if rooms.encoding != 0:
        return decode_template_room(rom, header, rooms, rx, ry), rooms
    addr = room_tile_stream(rom, header, rooms, rx, ry)
    return decode_room_tiles(rom, header.room_bank, addr, rooms.rle_size), rooms


def authored_metatiles(path):
    """(map, metatile) pairs with an authored placement; map -1 means every map."""
    out, skipped = set(), []
    if not os.path.isfile(path):
        return None
    for line in open(path):
        line = line.split("#", 1)[0].split()
        if len(line) < 3:
            continue
        try:
            # `02,04,05,06 $28 ...` — every map sharing one tileset. The C++ reader has taken
            # comma-separated keys since they were added; this parser did not, and because a bad
            # token here just `continue`s, 176 real placements silently vanished and the census
            # reported map $00 dropping from 94.7% to 41.3% authored. A parser that skips what it
            # cannot read reports someone else's work as missing.
            maps = ([-1] if line[0] == "*"
                    else [int(tok.lstrip("$"), 16) for tok in line[0].split(",")])
            metatile = int(line[1].lstrip("$"), 16)
        except ValueError:
            skipped.append(" ".join(line))
            continue
        for map_id in maps:
            out.add((map_id, metatile))
    if skipped:
        print(f"warning: {len(skipped)} placement line(s) unparsed and treated as UNAUTHORED. "
              f"First: {skipped[0]!r}", file=sys.stderr)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=os.environ.get("FFA_ROM"),
                    help="the BASE ROM (default: $FFA_ROM)")
    ap.add_argument("--harvest", default=HARVEST_DIR)
    ap.add_argument("--shapes", default=SHAPES)
    ap.add_argument("--map", help="report one map's rooms individually, e.g. --map 0d")
    ap.add_argument("--check", action="store_true",
                    help="exit non-zero if any harvested room disagrees with the ROM")
    args = ap.parse_args()

    if not args.rom or not os.path.isfile(args.rom):
        print(f"error: no base ROM at {args.rom!r}. Pass --rom or set FFA_ROM (see .env).",
              file=sys.stderr)
        return 2
    if not os.path.isdir(args.harvest):
        # A missing corpus is a refusal, not an empty report: "0 rooms disagree" out of a directory
        # that does not exist reads exactly like a clean bill of health.
        print(f"error: no harvest directory at {args.harvest}. Nothing was searched. "
              f"Run ./scripts/explore.sh to record rooms as you play.", file=sys.stderr)
        return 2

    rooms, files = read_harvest(args.harvest)
    if not rooms:
        print(f"error: {len(files)} file(s) in {args.harvest} and not one parsable room in them.",
              file=sys.stderr)
        return 2

    rom = Rom(open(args.rom, "rb").read())
    headers = read_map_headers(rom)
    authored = authored_metatiles(args.shapes)

    # ── per-room comparison ─────────────────────────────────────────────────────────────────────
    agree = disagree = undecodable = 0
    problems = []
    per_map = collections.defaultdict(lambda: {"base": set(), "dx": set(), "pal": set(),
                                               "rgb": set(), "bad": 0, "tiles": set()})
    for (map_id, rx, ry, dx), h in sorted(rooms.items()):
        entry = per_map[map_id]
        entry["dx" if dx else "base"].add((rx, ry))
        if h.palettes:
            entry["pal"].add((rx, ry))
        if h.colours:
            entry["rgb"].add((rx, ry))
        entry["tiles"].update(h.tiles)
        try:
            grid, _ = decode(rom, headers, map_id, rx, ry)
        except (RomError, IndexError) as e:
            undecodable += 1
            problems.append((map_id, rx, ry, dx, f"could not decode: {e}"))
            continue
        bad = [i for i in range(ROOM_TILES) if grid[i] != h.tiles[i]]
        if bad:
            disagree += 1
            entry["bad"] += 1
            where = ", ".join(f"({i % 10},{i // 10}) rom ${grid[i]:02x} vs game ${h.tiles[i]:02x}"
                              for i in bad[:4])
            problems.append((map_id, rx, ry, dx, f"{len(bad)}/80 cells differ: {where}"))
        else:
            agree += 1

    total = agree + disagree + undecodable
    print(f"ROOM DECODE — {total} harvested room-visit(s) from {len(files)} file(s)")
    print(f"  {agree} agree with the ROM exactly, {disagree} differ, {undecodable} could not be "
          f"decoded")
    for map_id, rx, ry, dx, why in problems[:20]:
        print(f"    map ${map_id:02x} room ({rx},{ry}) {'DX ' if dx else 'base'}: {why}")
    if len(problems) > 20:
        print(f"    ... and {len(problems) - 20} more")

    # ── does DX lay out rooms the same as the base image ────────────────────────────────────────
    both = [(m, x, y) for (m, x, y, dx) in rooms if dx and (m, x, y, False) in rooms]
    dx_only = sum(1 for (m, x, y, dx) in rooms if dx)
    print()
    print(f"DX vs BASE LAYOUT — every DX room is compared against the BASE ROM's own decode above, "
          f"so the {sum(1 for k in rooms if k[3])} DX visit(s) counted there ARE that comparison.")
    if both:
        same = 0
        for m, x, y in both:
            if rooms[(m, x, y, True)].tiles == rooms[(m, x, y, False)].tiles:
                same += 1
        print(f"  {same} of {len(both)} room(s) walked on BOTH images loaded identical indices.")
    else:
        print(f"  No room has been walked on both images, so the two are only compared through the "
              f"ROM decode, never directly. {dx_only} DX visit(s), "
              f"{sum(1 for k in rooms if not k[3])} base visit(s).")

    # ── coverage, and where to go ───────────────────────────────────────────────────────────────
    print()
    print("COVERAGE BY MAP")
    print(f"  {'map':>4}  {'rooms':>11}  {'walked':>6}  {'on DX':>5}  {'pal idx':>7}  "
          f"{'colours':>7}  {'metatiles':>9}  authored")
    todo = []
    for map_id in range(len(headers)):
        try:
            rooms_hdr = read_map_rooms(rom, headers[map_id])
            n = rooms_hdr.width * rooms_hdr.height
        except RomError:
            n = 0
        e = per_map.get(map_id)
        walked = len(e["base"] | e["dx"]) if e else 0
        on_dx = len(e["dx"]) if e else 0
        pal = len(e["pal"]) if e else 0
        rgb = len(e["rgb"]) if e else 0
        seen = sorted(e["tiles"]) if e else []
        if authored is None:
            auth = "?"
        else:
            have = sum(1 for t in seen if (map_id, t) in authored or (-1, t) in authored)
            auth = f"{have}/{len(seen)}" if seen else "-"
        print(f"  ${map_id:02x}  {n:>11}  {walked:>6}  {on_dx:>5}  {pal:>7}  {rgb:>7}  "
              f"{len(seen):>9}  {auth}")
        if n:
            todo.append((n - walked, n, walked, on_dx, map_id))

    print()
    print("WHERE TO WALK NEXT — by unvisited rooms, and whether the coloured image has been there")
    for missing, n, walked, on_dx, map_id in sorted(todo, reverse=True)[:6]:
        note = "never on DX" if on_dx == 0 else f"{on_dx} room(s) on DX"
        print(f"  map ${map_id:02x}: {missing} of {n} room(s) unvisited, {note}")
    no_rgb = sorted(m for m in per_map if per_map[m]["dx"] and not per_map[m]["rgb"])
    if no_rgb:
        print(f"  walked on DX before the harvest recorded COLOURS, so their palettes are indices "
              f"with no rrggbb behind them: {', '.join(f'${m:02x}' for m in no_rgb)} — one more "
              f"visit each fills that in")
    coloured = [m for m in per_map if not per_map[m]["dx"]]
    if coloured:
        print(f"  maps walked ONLY on the base image, so no colour was recorded for them: "
              f"{', '.join(f'${m:02x}' for m in sorted(coloured))}")

    if args.map is not None:
        map_id = int(args.map.lstrip("$"), 16)
        print()
        print(f"MAP ${map_id:02x} — room by room")
        rooms_hdr = read_map_rooms(rom, headers[map_id])
        for ry in range(rooms_hdr.height):
            row = []
            for rx in range(rooms_hdr.width):
                dx = (map_id, rx, ry, True) in rooms
                base = (map_id, rx, ry, False) in rooms
                row.append("DX" if dx else ("--" if base else "  ") if base or dx else " .")
            print("   " + " ".join(row))
        print("   DX = walked on the coloured image · -- = base only · . = never visited")

    if args.check:
        if disagree or undecodable:
            print()
            print(f"FAIL: {disagree} room(s) disagree with the ROM and {undecodable} could not be "
                  f"decoded.")
            return 1
        print()
        print(f"PASS: all {agree} harvested room-visit(s) match the ROM decode exactly.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
