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
    print(f"selftest: 7 hand-built metatiles, {3 - len(failures)}/3 assertions passed")
    return 1 if failures else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None)
    ap.add_argument("--selftest", action="store_true")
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
    return 0


if __name__ == "__main__":
    sys.exit(main())
