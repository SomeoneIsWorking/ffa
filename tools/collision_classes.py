#!/usr/bin/env python3
"""How many of the ROM's metatiles each branch of the collision rule actually reaches.

    python3 tools/collision_classes.py                 # reads the ROM from .env or FFA_ROM
    python3 tools/collision_classes.py --selftest      # must produce a positive, no ROM needed

WHY THIS EXISTS. src/world/collision.h transcribes checkTileCollision (bank00:$190f) branch by
branch, including the second stage the port used to be missing — the half-tile parity test at
$1a0b. A transcription is only worth having if the branches it adds are REACHED, and "the rule now
has more branches" is not evidence of that. This counts, over the ROM's own metatile tables, how
many metatiles land in each branch. If the half-parity count were zero, the second stage would be
dead code and the one-line predicate it replaced would have been adequate.

It is also the honest denominator for the renderer's judgement in src/world/rom_data.h: that file
maps half-parity cells to floor and door-dependent cells to obstacle, and the size of both classes
is the size of what that judgement is deciding.

WHAT IT CANNOT SEE. It reads the ROM's static tables only. It does not know which metatiles a
room actually places, which the door path would open, or what the game does at runtime — so a
count here is "how many DISTINCT metatiles take this branch", never "how often it fires in play".
Use tools/coverage.py for what has actually been walked.
"""
import argparse
import collections
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "extract"))
import ffa_rom  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The two fields whose bits are a PAIR, from src/world/collision.h. Each maps
# value-of-the-field -> the branch of checkTileCollision it reaches.
FIELDS = {
    "land ($30, checkTileCollision .land $1983)": (0x30, {
        0x00: "door-dependent — getDoorStatus decides ($1991)",
        0x10: "half-tile: passable iff (D & E) odd ($1a28)",
        0x20: "half-tile: passable iff ((D+1) & E) odd ($1a20)",
        0x30: "open at every quadrant",
    }),
    "water ($c0, checkTileCollision .water $1957)": (0xC0, {
        0x00: "blocked",
        0x40: "half-tile: passable iff D odd ($197d)",
        0x80: "half-tile: passable iff (D+1) odd ($1977)",
        0xC0: "open at every quadrant",
    }),
}


def find_rom(explicit):
    """The same search order the gates use. Returns a path or exits non-zero saying it read
    NOTHING — an empty histogram from a missing ROM must not look like a ROM with no metatiles."""
    if explicit:
        return explicit
    if os.environ.get("FFA_ROM"):
        return os.environ["FFA_ROM"]
    env_path = os.path.join(REPO, ".env")
    if os.path.isfile(env_path):
        for line in open(env_path):
            line = line.split("#", 1)[0].strip()
            if line.startswith("FFA_ROM") and "=" in line:
                return line.split("=", 1)[1].strip().strip("\"'")
    for name in ("rom.gb", "ffa.gb"):
        p = os.path.join(REPO, name)
        if os.path.isfile(p):
            return p
    return None


def histogram(rom):
    headers = ffa_rom.read_map_headers(rom)
    counts = {name: collections.Counter() for name in FIELDS}
    per_map = {}
    total = 0
    for h in headers:
        tiles = ffa_rom.read_metatiles(rom, h)
        per_map[h.index] = len(tiles)
        for m in tiles:
            word = m.attr_a | (m.attr_b << 8)
            for name, (mask, _) in FIELDS.items():
                counts[name][word & mask] += 1
            total += 1
    return headers, counts, per_map, total


def report(headers, counts, per_map, total):
    print(f"metatiles read: {total} across {len(headers)} map header(s) "
          f"({', '.join(f'${i:02x}:{n}' for i, n in sorted(per_map.items()))})")
    reached = 0
    for name, (mask, labels) in FIELDS.items():
        print(f"\n{name}")
        for value in sorted(labels):
            n = counts[name][value]
            if n:
                reached += 1
            print(f"  ${value:02x}  {n:5}  {100 * n / total:5.1f}%   {labels[value]}")
        half = sum(counts[name][v] for v in labels if v not in (0, mask))
        print(f"  half-tile branches together: {half} ({100 * half / total:.1f}%)")
    print(f"\n{reached} of {sum(len(l) for _, l in FIELDS.values())} branches are reached by at "
          f"least one metatile. A branch with 0 is dead code in this ROM and should be "
          f"questioned, not kept for symmetry.")
    return reached


def where_to_walk(rom):
    """Which maps hold the half-tile terrain, so the branch that is hardest to exercise can be.

    `ffa --check-collision` verifies the rule against real play, and its honest weakness is that
    the half-tile branches are ~7% of metatiles and a player walking normally may never touch one.
    A warning that says "go find some" is only useful with an address attached."""
    print("\n== where the half-tile branches live (walk here to exercise them) ==")
    headers = ffa_rom.read_map_headers(rom)
    any_found = False
    for h in headers:
        tiles = ffa_rom.read_metatiles(rom, h)
        land = [i for i, m in enumerate(tiles)
                if (m.attr_a | (m.attr_b << 8)) & 0x30 in (0x10, 0x20)]
        water = [i for i, m in enumerate(tiles)
                 if (m.attr_a | (m.attr_b << 8)) & 0xC0 in (0x40, 0x80)]
        if not land and not water:
            continue
        any_found = True
        parts = []
        if land:
            parts.append(f"land {len(land)}: " + " ".join(f"${i:02x}" for i in land[:12]) +
                         (" ..." if len(land) > 12 else ""))
        if water:
            parts.append(f"water {len(water)}: " + " ".join(f"${i:02x}" for i in water[:12]) +
                         (" ..." if len(water) > 12 else ""))
        print(f"  map ${h.index:02x}  " + "   ".join(parts))
    if not any_found:
        print("  NONE in any of the 16 maps — which would mean the second stage is unreachable "
              "and this ROM never uses half-tile terrain. Treat that as a finding, not a blank.")


def half_tile_indices(rom, header):
    """(land, water) sets of metatile indices on this map that take a half-tile branch."""
    tiles = ffa_rom.read_metatiles(rom, header)
    land, water = set(), set()
    for i, m in enumerate(tiles):
        word = m.attr_a | (m.attr_b << 8)
        if word & 0x30 in (0x10, 0x20):
            land.add(i)
        if word & 0xC0 in (0x40, 0x80):
            water.add(i)
    return land, water


def attr_word(mts, index):
    """The metatile's 16-bit attribute word — the thing checkTileCollision is handed."""
    m = mts[index]
    return m.attr_a | (m.attr_b << 8)


def rooms_to_walk(rom, limit):
    """WHICH ROOMS place half-tile terrain — the coordinates you can actually steer to.

    Naming the metatile INDICES (above) says the terrain exists somewhere on a map; it does not say
    where to go, and a map is up to 32x32 rooms. This decodes every room and reports the ones that
    place a half-tile metatile, richest first, so `--explore` can be pointed at one and the second
    stage of the rule can finally be exercised against the running game.

    Decode failures are COUNTED AND NAMED, never skipped quietly: a map whose rooms fail to parse
    would otherwise contribute zero rooms and read as "no half-tile terrain here"."""
    print("\n== rooms that PLACE half-tile terrain (steer --explore to these) ==")
    headers = ffa_rom.read_map_headers(rom)
    hits, decoded, failed = [], 0, collections.Counter()
    for h in headers:
        try:
            land, water = half_tile_indices(rom, h)
            rooms = ffa_rom.read_map_rooms(rom, h)
            mts = ffa_rom.read_metatiles(rom, h)
        except Exception as exc:                                  # noqa: BLE001 — reported, below
            failed[f"map ${h.index:02x} header/metatiles: {exc}"] += 1
            continue
        if not land and not water:
            continue
        for ry in range(rooms.height):
            for rx in range(rooms.width):
                try:
                    if rooms.encoding != 0:
                        cells = ffa_rom.decode_template_room(rom, h, rooms, rx, ry)
                    else:
                        addr = ffa_rom.room_tile_stream(rom, h, rooms, rx, ry)
                        cells = ffa_rom.decode_room_tiles(rom, h.room_bank, addr, rooms.rle_size)
                except Exception as exc:                          # noqa: BLE001 — reported, below
                    failed[f"map ${h.index:02x}: {type(exc).__name__}"] += 1
                    continue
                decoded += 1
                nl = sum(1 for c in cells if c in land)
                nw = sum(1 for c in cells if c in water)
                # WHAT THE GAME ACTUALLY EVALUATES IS A PAIR, NOT A CELL. checkObjectTileCollisions
                # ANDs metatile (d,e) with (d,e+1) at $18c7-$18d4 and only then branches, so a room
                # ranked by how many half-tile METATILES it holds is ranked by a number the rule
                # never sees. It matters: map $01 room (4,7) holds 6 half-tile metatiles and only 2
                # positions where the AND is still half-tile, and map $00 room (11,9) holds 1 and
                # ZERO — steering there could never have exercised the branch. Reported beside the
                # cell count rather than instead of it, because the two disagreeing is the point.
                pl, pw, spots = 0, 0, []
                for r in range(8):
                    for c in range(9):
                        w = attr_word(mts, cells[r * 10 + c]) & attr_word(mts, cells[r * 10 + c + 1])
                        if (w & 0x30) in (0x10, 0x20):
                            pl += 1
                            spots.append((c, r))
                        if (w & 0xc0) in (0x40, 0x80):
                            pw += 1
                            spots.append((c, r))
                if pl or pw:
                    hits.append((pl + pw, h.index, rx, ry, nl, nw, pl, pw, spots))

    hits.sort(key=lambda t: (-t[0], t[1], t[2], t[3]))
    for n, m, rx, ry, nl, nw, pl, pw, spots in hits[:limit]:
        parts = []
        if pl:
            parts.append(f"{pl} land")
        if pw:
            parts.append(f"{pw} water")
        where = " ".join(f"({a},{b})" for a, b in sorted(set(spots))[:8])
        print(f"  map ${m:02x} room ({rx},{ry})  {n:3} PAIR position(s) the rule sees "
              f"({', '.join(parts)}); {nl + nw} half-tile metatile(s) of 80")
        print(f"      walk to metatile {where}{' ...' if len(set(spots)) > 8 else ''}")
    if len(hits) > limit:
        print(f"  ... and {len(hits) - limit} more (--rooms N to see them)")

    # The denominator, always — including when the answer is none.
    print(f"  {len(hits)} of {decoded} decoded room(s) place half-tile terrain"
          + (f"; {sum(failed.values())} room(s) failed to decode and were NOT searched" if failed
             else "; every room on every half-tile map decoded"))
    for why, n in failed.most_common(5):
        print(f"    NOT SEARCHED: {n} x {why}")
    if not hits and decoded:
        print("  NONE — every half-tile metatile exists in a table but no room places one. That is "
              "a finding about the second stage being unreachable IN PRACTICE, not a blank result.")
    return hits


def selftest():
    """Feed a hand-built table whose answer is known, so the instrument is proven to produce a
    POSITIVE. Without this, a run against a ROM whose metatiles failed to decode would print
    zeros everywhere and read exactly like a ROM with no half-tile terrain."""
    class FakeHeader:
        index = 0
    class FakeTile:
        def __init__(self, a, b):
            self.attr_a, self.attr_b = a, b

    tiles = [FakeTile(0x00, 0), FakeTile(0x10, 0), FakeTile(0x20, 0), FakeTile(0x30, 0),
             FakeTile(0x40, 0), FakeTile(0x80, 0), FakeTile(0xC0, 0)]
    counts = {name: collections.Counter() for name in FIELDS}
    for t in tiles:
        word = t.attr_a | (t.attr_b << 8)
        for name, (mask, _) in FIELDS.items():
            counts[name][word & mask] += 1
    land = counts["land ($30, checkTileCollision .land $1983)"]
    water = counts["water ($c0, checkTileCollision .water $1957)"]
    failures = []
    if land[0x10] != 1 or land[0x20] != 1:
        failures.append(f"land half-tile: want 1 and 1, got {land[0x10]} and {land[0x20]}")
    if water[0x40] != 1 or water[0x80] != 1:
        failures.append(f"water half-tile: want 1 and 1, got {water[0x40]} and {water[0x80]}")
    if land[0x30] != 1:
        failures.append(f"land open: want 1, got {land[0x30]}")
    for f in failures:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    # The room locator gets the same treatment: a hand-built map whose answer is known, so a run
    # that reports "no room places half-tile terrain" is known to be capable of the other answer.
    class FakeRom:
        pass
    fake_tiles = [FakeTile(0x30, 0), FakeTile(0x10, 0), FakeTile(0xC0, 0), FakeTile(0x40, 0)]
    saved = ffa_rom.read_metatiles
    ffa_rom.read_metatiles = lambda rom, header: fake_tiles
    try:
        land, water = half_tile_indices(FakeRom(), FakeHeader())
    finally:
        ffa_rom.read_metatiles = saved
    if land != {1} or water != {3}:
        failures.append(f"half_tile_indices: want land {{1}} water {{3}}, got {land} and {water}")

    print(f"selftest: 7 hand-built metatiles + a 4-tile map, {4 - len(failures)}/4 "
          f"assertions passed")
    return 1 if failures else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None)
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--rooms", type=int, default=15,
                    help="how many half-tile rooms to list (default 15)")
    args = ap.parse_args()
    if args.selftest:
        return selftest()

    path = find_rom(args.rom)
    if not path or not os.path.isfile(path):
        print("error: no ROM found (checked --rom, FFA_ROM, .env, rom.gb, ffa.gb). "
              "READ NOTHING — this is not a result.", file=sys.stderr)
        return 2
    rom = ffa_rom.Rom(open(path, "rb").read())
    headers, counts, per_map, total = histogram(rom)
    if total == 0:
        print("error: 0 metatiles decoded from a ROM that loaded. The tables did not parse; "
              "this is a failure, not an empty histogram.", file=sys.stderr)
        return 2
    report(headers, counts, per_map, total)
    where_to_walk(rom)
    rooms_to_walk(rom, args.rooms)
    return 0


if __name__ == "__main__":
    sys.exit(main())
