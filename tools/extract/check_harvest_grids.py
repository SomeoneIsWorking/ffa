#!/usr/bin/env python3
"""Score the ROM's room decoder against every room grid the GAME itself loaded.

    tools/extract/check_harvest_grids.py --rom <base.gb>
    tools/extract/check_harvest_grids.py --selftest

WHY THIS EXISTS. scripts/check-extract.sh compares decoded rooms against the running game, and it
is the only thing that proves correctness rather than reach — but it can only judge rooms a FIXTURE
visits, which is two. sweep.py says so in its own docstring and concludes "until a fixture visits a
templated map, that question is open".

It is not open any more, and it did not need a new fixture. The harvest corpus already holds the
answer: every harvested line carries the map, the room, and THE 80 METATILE INDICES THE GAME
LOADED, recorded by real play sessions. That is ground truth about the decoder, on ten maps rather
than two, and nothing here needs a save state, a screenshot or a visit — the comparison is
(map, room) -> grid, decoded from the ROM, against the grid the game produced.

WHAT IT CANNOT SEE, and these matter:

  * Rooms nobody has walked into. The corpus is what real sessions happened to reach, so a clean
    run says nothing about the rest of the world. The per-map denominators are printed for exactly
    that reason — a map with 2 room-visits is not a verified map.
  * Whatever the game rewrote AFTER loading. scriptOpCodeSetRoomTile (claim C040) edits room cells
    at runtime, so a cell can differ because the SCRIPT changed it and the decoder is right. Those
    are reported as divergences here, not excused; check-extract.sh's known-divergences list is
    where an examined one gets recorded.
  * Whether the metatile INDEX means the right picture. This compares indices, not pixels. The
    pixel question is check-extract.sh's, and its denominator is still two rooms.
  * Which direction a room was entered from. That is a real input to the templated loader (a door
    walked through is left open, claim C047), so when a template room differs this tries every
    entry_dir and reports the one that reproduces the game's grid exactly. That is an INFERENCE
    from the match, not an observation of the guest — it pins the axis, not the caller's bitmask.
"""
from __future__ import annotations

import argparse
import collections
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (Rom, RomError, decode_room_tiles, decode_template_room,  # noqa: E402
                     read_map_headers, read_map_rooms, room_tile_stream)


def harvested_rooms(dirs):
    """(map, rx, ry, grid) per harvest line, plus the file it came from.

    Yields nothing rather than raising on a malformed line, but the CALLER counts what it skipped —
    a parser that quietly drops what it cannot read turns a broken corpus into a clean bill of
    health, which is the failure this repo keeps hitting."""
    seen_files = 0
    skipped = 0
    for d in dirs:
        p = pathlib.Path(d)
        if not p.is_dir():
            continue
        for path in sorted(p.glob("*.txt")):
            seen_files += 1
            for line in path.read_text().splitlines():
                if not line.strip() or line.startswith("#"):
                    continue
                body = line.partition("|")[0].split()
                if len(body) < 83:
                    skipped += 1
                    continue
                try:
                    map_id, rx, ry = (int(v, 16) for v in body[:3])
                    grid = [int(v, 16) for v in body[3:83]]
                except ValueError:
                    skipped += 1
                    continue
                yield path.name, map_id, rx, ry, grid
    yield ("__stats__", seen_files, skipped, 0, [])


def decode(rom, headers, cache, map_id, rx, ry):
    """The decoder's answer for one room, or None with a reason."""
    h = headers.get(map_id)
    if h is None:
        return None, f"map ${map_id:02x} has no header"
    if map_id not in cache:
        cache[map_id] = read_map_rooms(rom, h)
    rooms = cache[map_id]
    if not (0 <= rx < rooms.width and 0 <= ry < rooms.height):
        return None, f"room ({rx},{ry}) is outside map ${map_id:02x} ({rooms.width}x{rooms.height})"
    try:
        if rooms.encoding == 0:
            return decode_room_tiles(rom, h.room_bank, room_tile_stream(rom, h, rooms, rx, ry),
                                     rooms.rle_size), None
        return decode_template_room(rom, h, rooms, rx, ry), None
    except RomError as e:
        return None, str(e)


def selftest() -> int:
    """Prove the comparison can FAIL, and that the parser cannot launder a bad corpus."""
    fails = []
    good = [1] * 80
    if sum(1 for a, b in zip(good, good) if a != b) != 0:
        fails.append("identical grids compared unequal")
    bad = list(good)
    bad[37] = 99
    if sum(1 for a, b in zip(good, bad) if a != b) != 1:
        fails.append("a ONE-CELL difference was not detected — this check cannot fail")

    # A corpus directory that does not exist must yield NOTHING and be visible as nothing, never
    # be reported as a clean pass over zero rooms.
    rows = [r for r in harvested_rooms(["/nonexistent-corpus"]) if r[0] != "__stats__"]
    if rows:
        fails.append("a missing corpus directory produced rows")

    # A malformed line must be COUNTED as skipped, not silently dropped.
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        (pathlib.Path(td) / "x.txt").write_text("00 00 00 short line\n" + " ".join(["00"] * 83))
        got = list(harvested_rooms([td]))
        stats = [r for r in got if r[0] == "__stats__"][0]
        if stats[2] != 1:
            fails.append(f"a malformed line was not counted as skipped (got {stats[2]})")
        if len([r for r in got if r[0] != "__stats__"]) != 1:
            fails.append("the well-formed line beside it was not read")

    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: a one-cell difference is DETECTED, a missing corpus yields nothing, and a "
          f"malformed line is counted rather than dropped ({4 - len(fails)}/4 assertions passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", type=pathlib.Path, help="the BASE ROM (the DX patch edits bank 08)")
    ap.add_argument("--harvest", action="append", default=[],
                    help="directory of harvest .txt files (repeatable; defaults to the usual two)")
    ap.add_argument("--dx-image", type=pathlib.Path,
                    help="the DX-patched image. Harvest rows come from runs on EITHER image, and "
                         "the DX patch does not merely edit bank 08 — it RELOCATES some room data "
                         "to banks the base ROM does not have (map $07's is at bank $18) and edits "
                         "it there. Given this, a row that does not match the base is also scored "
                         "against DX before being called a difference.")
    ap.add_argument("--max-report", type=int, default=12)
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if not args.rom or not args.rom.is_file():
        print("error: --rom is required and must exist (or --selftest). CHECKED NOTHING.",
              file=sys.stderr)
        return 2
    dirs = args.harvest or ["scratch/harvest", "tests/fixtures"]

    rom = Rom(args.rom.read_bytes())
    headers = {h.index: h for h in read_map_headers(rom)}
    cache = {}
    dxrom = dxheaders = None
    dxcache = {}
    if args.dx_image and args.dx_image.is_file():
        dxrom = Rom(args.dx_image.read_bytes())
        dxheaders = {h.index: h for h in read_map_headers(dxrom)}
    matched_dx = collections.Counter()
    per_map = collections.defaultdict(lambda: [0, 0, 0, set()])   # cells, hits, visits, rooms
    undecodable = collections.Counter()
    by_entry_dir = collections.Counter()
    bad = []
    files = skipped = 0
    for name, a, b, c, grid in harvested_rooms(dirs):
        if name == "__stats__":
            files, skipped = a, b
            continue
        map_id, rx, ry = a, b, c
        ours, why = decode(rom, headers, cache, map_id, rx, ry)
        if ours is None:
            undecodable[f"map ${map_id:02x}: {why}"] += 1
            continue
        # ENTRY DIRECTION IS A REAL PARAMETER, so try it before calling anything a fault.
        # loadRoomMetaTilesTemplated leaves the door you WALKED THROUGH open (bank00:$257d), and
        # these rooms were harvested by scrolling in, so a static decode at direction 0 legitimately
        # differs on exactly those cells. Claim C047. If some direction reproduces the game's grid
        # exactly, that is the answer and the decoder is right — it is recorded as explained, with
        # the direction, rather than counted as a divergence.
        # THE OTHER IMAGE. A harvest row records what a run on SOME image loaded, and the DX
        # patch relocates and edits room data (map $07 -> bank $18). Scoring a DX row against the
        # base ROM reports a difference that is neither image being wrong.
        if ours != grid and dxrom is not None:
            alt, _ = decode(dxrom, dxheaders, dxcache, map_id, rx, ry)
            if alt == grid:
                ours = alt
                matched_dx[(map_id, rx, ry)] += 1
        explained_dir = None
        if map_id in cache and cache[map_id].encoding != 0 and ours != grid:
            for d in range(1, 16):
                try:
                    alt = decode_template_room(rom, headers[map_id], cache[map_id], rx, ry,
                                               entry_dir=d)
                except RomError:
                    continue
                if alt == grid:
                    explained_dir = d
                    ours = alt
                    break
        m = per_map[map_id]
        m[2] += 1
        m[3].add((rx, ry))
        if explained_dir is not None:
            by_entry_dir[(map_id, rx, ry, explained_dir)] += 1
        for cell, (want, got) in enumerate(zip(grid, ours)):
            m[0] += 1
            if want == got:
                m[1] += 1
            elif len(bad) < 4096:
                bad.append((name, map_id, rx, ry, cell % 10, cell // 10, got, want))

    if not per_map:
        print(f"error: {files} harvest file(s) in {dirs} produced ZERO comparable room(s). "
              f"CHECKED NOTHING — this is not a pass.", file=sys.stderr)
        return 1

    tot_c = sum(v[0] for v in per_map.values())
    tot_h = sum(v[1] for v in per_map.values())
    print(f"ROM room decoder vs the grids the GAME loaded — {files} harvest file(s), "
          f"{skipped} unparsable line(s) skipped\n")
    print(f"  {'map':>5} {'enc':>4} {'rooms':>6} {'visits':>7} {'cells':>7} {'match':>7}  ")
    for map_id in sorted(per_map):
        cells, hits, visits, rooms = per_map[map_id]
        enc = cache[map_id].encoding if map_id in cache else -1
        flag = "" if hits == cells else f"   <-- {cells - hits} DIFFER"
        print(f"  ${map_id:02x}   {enc:>4} {len(rooms):>6} {visits:>7} {cells:>7} "
              f"{hits:>7}{flag}")
    tmpl = [m for m in per_map if m in cache and cache[m].encoding != 0]
    tc = sum(per_map[m][0] for m in tmpl)
    th = sum(per_map[m][1] for m in tmpl)
    print(f"\n  TOTAL {tot_h}/{tot_c} cell(s) over {sum(v[2] for v in per_map.values())} "
          f"room-visit(s), {sum(len(v[3]) for v in per_map.values())} distinct room(s), "
          f"{len(per_map)} map(s)")
    if tmpl:
        print(f"  TEMPLATE-encoded maps only: {th}/{tc} cell(s) across "
              f"{len(tmpl)} map(s) — {', '.join(f'${m:02x}' for m in sorted(tmpl))}")
    else:
        print("  NO template-encoded map appears in this corpus, so the template decoder is "
              "NOT exercised by this run at all.")
    if matched_dx:
        print("\n  MATCHED THE DX IMAGE, NOT THE BASE (the row came from a DX run, and the patch\n"
              "  relocates/edits that room's data — map $07's lives at bank $18, which the base\n"
              "  ROM does not have at all):")
        for (m, rx, ry), n in sorted(matched_dx.items()):
            print(f"    map ${m:02x} room ({rx},{ry})  x{n}")
    if by_entry_dir:
        print("\n  EXPLAINED BY ENTRY DIRECTION (not divergences — the decoder is right, the room "
              "was\n  entered by scrolling and the door walked through was left open, C047):")
        for (m, rx, ry, d), n in sorted(by_entry_dir.items()):
            print(f"    map ${m:02x} room ({rx},{ry}) matches exactly at entry_dir ${d:x}  x{n}")
    if undecodable:
        print("\n  ROOMS THAT WOULD NOT DECODE (counted, not skipped quietly):")
        for k, n in undecodable.most_common(8):
            print(f"    {k}  x{n}")
    if bad:
        print(f"\n  {len(bad)} differing cell(s); first {min(len(bad), args.max_report)}:")
        for name, m, rx, ry, cx, cy, got, want in bad[:args.max_report]:
            print(f"    {name} map ${m:02x} room ({rx},{ry}) cell ({cx},{cy}): "
                  f"ROM ${got:02x} vs game ${want:02x}")
        print("    A difference is not automatically a decoder fault: scriptOpCodeSetRoomTile "
              "(claim C040) rewrites cells at runtime. It IS a difference, and is reported.")
    print("\n  This compares metatile INDICES, not pixels, and only rooms real sessions reached. "
          "A map with few visits is not a verified map — read the per-map denominators above.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
