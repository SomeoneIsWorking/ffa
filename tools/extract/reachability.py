#!/usr/bin/env python3
"""Which rooms can a land walker reach from here, according to the ROM alone?

    tools/extract/reachability.py --rom <path> --map 0 --from 11,9
    tools/extract/reachability.py --selftest

WHY THIS EXISTS. The explorer's room count was read as evidence about the WORLD — "six rooms, so
the terrain must gate it" — when it is evidence about the explorer. There was no independent answer
to compare it against, and I committed that wrong conclusion before building one. This is the
independent answer: a flood fill over the ROM's own room grids and metatile attributes, across room
boundaries, with no emulator and no explorer involved.

TWO BOUNDS, ON PURPOSE, because one number here would be a false precision. The game's real
predicate is positional — it ANDs a metatile with its east neighbour, and the land mask is a PAIR
of bits with a half-tile parity rule (src/world/collision.h) — and neither bound reproduces it:

  optimistic   a cell counts as walkable if (attr & $30) != 0 for the metatile alone. Over-counts:
               it admits half-tile cells the player can only enter at some quadrants.
  strict       the metatile ANDed with its east neighbour must have BOTH land bits. Under-counts:
               it refuses every half-tile cell outright.

The truth is between them. What the pair is FOR is bracketing a claim: if the explorer's count sits
below the strict bound, the explorer is the limit and no story about terrain is needed.

WHAT IT CANNOT SEE. Doors (attr & $30 == 0 cells that the game opens), anything a script changes
(claim C040), and every non-walking way to move — boat, chocobo, teleport. So it answers "walking,
on the room data as loaded", which is exactly the question the explorer is trying to answer too.
"""
from __future__ import annotations

import argparse
import pathlib
import sys
from collections import deque

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (map_arg, Rom, RomError, decode_room_tiles, decode_template_room,  # noqa: E402
                     read_map_headers, read_map_rooms, read_metatiles, room_tile_stream)

ROOM_W, ROOM_H = 10, 8


class World:
    def __init__(self, rom: Rom, map_id: int):
        self.rom = rom
        self.header = next((h for h in read_map_headers(rom) if h.index == map_id), None)
        if self.header is None:
            raise RomError(f"no map {map_id:#04x}")
        self.rooms = read_map_rooms(rom, self.header)
        self.metatiles = read_metatiles(rom, self.header)
        self._grids: dict[tuple[int, int], list[int]] = {}

    def grid(self, rx: int, ry: int) -> list[int]:
        key = (rx, ry)
        if key not in self._grids:
            if self.rooms.encoding == 0:
                addr = room_tile_stream(self.rom, self.header, self.rooms, rx, ry)
                self._grids[key] = decode_room_tiles(self.rom, self.header.room_bank, addr,
                                                     self.rooms.rle_size)
            else:
                self._grids[key] = decode_template_room(self.rom, self.header, self.rooms, rx, ry)
        return self._grids[key]

    def word(self, mt: int) -> int:
        m = self.metatiles[mt]
        return m.attr_a | (m.attr_b << 8)

    def optimistic(self, rx: int, ry: int, cell: int) -> bool:
        return (self.word(self.grid(rx, ry)[cell]) & 0x30) != 0

    def strict(self, rx: int, ry: int, cell: int) -> bool:
        col, row = cell % ROOM_W, cell // ROOM_W
        a = self.word(self.grid(rx, ry)[cell])
        if col < ROOM_W - 1:
            b = self.word(self.grid(rx, ry)[cell + 1])
        elif rx + 1 < self.rooms.width:
            b = self.word(self.grid(rx + 1, ry)[row * ROOM_W])
        else:
            return False
        return ((a & b) & 0x30) == 0x30


def flood(world: World, start_room, test):
    """(cells, rooms) reachable under `test`, crossing room boundaries. Empty if no walkable start."""
    rx0, ry0 = start_room
    start = next(((rx0, ry0, c) for c in range(ROOM_W * ROOM_H) if test(rx0, ry0, c)), None)
    if start is None:
        return set(), set()
    seen, queue, rooms = {start}, deque([start]), {(rx0, ry0)}
    while queue:
        rx, ry, cell = queue.popleft()
        col, row = cell % ROOM_W, cell // ROOM_W
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nc, nr, nrx, nry = col + dx, row + dy, rx, ry
            if nc < 0:
                nrx, nc = rx - 1, ROOM_W - 1
            elif nc >= ROOM_W:
                nrx, nc = rx + 1, 0
            if nr < 0:
                nry, nr = ry - 1, ROOM_H - 1
            elif nr >= ROOM_H:
                nry, nr = ry + 1, 0
            if not (0 <= nrx < world.rooms.width and 0 <= nry < world.rooms.height):
                continue
            try:
                if not test(nrx, nry, nr * ROOM_W + nc):
                    continue
            except RomError:
                continue          # a room that does not decode is not a way through
            node = (nrx, nry, nr * ROOM_W + nc)
            if node in seen:
                continue
            seen.add(node)
            rooms.add((nrx, nry))
            queue.append(node)
    return seen, rooms


def selftest() -> int:
    """Prove the flood can be BOUNDED and can be BLOCKED, on synthetic worlds with no ROM.

    The failure mode being ruled out is a flood that always reports everything, which would make
    any comparison against it meaningless — and would have "confirmed" the wrong conclusion this
    tool exists to correct."""
    fails = []

    class Fake:
        def __init__(self, w, h, open_cells):
            self.rooms = type("R", (), {"width": w, "height": h})()
            self.open = open_cells

        def test(self, rx, ry, cell):
            return (rx, ry, cell) in self.open

    # One room fully open, its neighbours sealed: the flood must stop at one room.
    one = Fake(4, 4, {(1, 1, c) for c in range(80)})
    _, rooms = flood(one, (1, 1), one.test)
    if rooms != {(1, 1)}:
        fails.append(f"a sealed room flooded to {sorted(rooms)} instead of just (1,1)")

    # A corridor of three rooms joined only along row 0: the flood must find exactly those three.
    cells = set()
    for rx in range(3):
        for c in range(ROOM_W):
            cells.add((rx, 0, c))
    corridor = Fake(4, 4, cells)
    _, rooms2 = flood(corridor, (0, 0), corridor.test)
    if rooms2 != {(0, 0), (1, 0), (2, 0)}:
        fails.append(f"a 3-room corridor flooded to {sorted(rooms2)}")

    # Nothing walkable at all must report nothing, not the whole map.
    empty = Fake(4, 4, set())
    cellsf, rooms3 = flood(empty, (0, 0), empty.test)
    if cellsf or rooms3:
        fails.append(f"an entirely sealed world reported {len(cellsf)} cell(s), {len(rooms3)} room(s)")

    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: sealed room stops at 1, corridor finds 3, empty world finds 0 "
          f"({3 - len(fails)}/3 assertions passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom")
    ap.add_argument("--map", type=map_arg, help="HEX map number, e.g. 0e")
    ap.add_argument("--from", dest="start", help="X,Y room to start the flood from")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if not args.rom or args.map is None or not args.start:
        print("error: --rom, --map and --from are required (or --selftest). FLOODED NOTHING.",
              file=sys.stderr)
        return 2
    if not pathlib.Path(args.rom).is_file():
        print(f"error: no ROM at {args.rom}. FLOODED NOTHING.", file=sys.stderr)
        return 2

    world = World(Rom(pathlib.Path(args.rom).read_bytes()), args.map)
    rx, ry = (int(v, 0) for v in args.start.split(","))
    print(f"map {args.map:#04x} is {world.rooms.width}x{world.rooms.height} rooms; "
          f"walking flood from ({rx},{ry}), ROM only")
    for name, test in (("optimistic", world.optimistic), ("strict", world.strict)):
        cells, rooms = flood(world, (rx, ry), test)
        print(f"  {name:<11} {len(cells):5} cell(s), {len(rooms):3} room(s)")
        if rooms:
            print("    " + " ".join(f"({a},{b})" for a, b in sorted(rooms)))
    print("  The truth is between the two — see the docstring. Compare an explorer's room count "
          "against the STRICT number: below it, the explorer is the limit, not the terrain.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
