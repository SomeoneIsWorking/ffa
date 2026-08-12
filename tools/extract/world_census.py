#!/usr/bin/env python3
"""What is the whole world, and how much of it is authored? Answered from the ROM alone.

    tools/extract/world_census.py --rom <base.gb>
    tools/extract/world_census.py --rom <base.gb> --map 0 --worklist 30
    tools/extract/world_census.py --selftest

WHY THIS EXISTS. Every existing coverage answer is keyed to where someone WALKED.
`tools/coverage.py` reads `scratch/harvest/` — rooms real play sessions happened to reach — and
even tells you "where to walk next"; `check_harvest_grids.py` scores the decoder against the grids
the game loaded, and says in its own docstring that rooms nobody walked into are invisible to it.
Both are the right tools for their questions, and both make the EXPLORER the instrument that
discovers the world. That is backwards for a port: the world is static data in the ROM, it is fully
decoded (`read_map_headers`, `read_map_rooms`, `decode_room_tiles`, `decode_template_room`), and
walking around to find out what is in it is archaeology against a file we can just read.

So this sweeps all 16 maps and every room in them, straight out of the ROM. No emulator, no save
state, no harvest, no explorer. It reports what the world IS — maps, rooms, cells, the metatile
census — and cross-references `data/diorama/shapes.txt` to say how much of it has an authored 3D
placement, with the unauthored metatiles ranked by HOW MANY CELLS OF THE WORLD THEY COVER. That
ranking is the authoring worklist, and it is impact-ordered rather than encounter-ordered: the
tile you see first while walking is not the tile that covers the most ground.

WHAT IT CANNOT SEE. These are structural, and a clean run does not mean they are absent:

  * WHAT A METATILE DEPICTS. This counts INDICES. Whether index $2c is a tree or a rock is exactly
    the judgement shapes.txt exists to make (claim C022 — the ROM carries two passability bits and
    no shape table), and nothing here can make it.
  * RUNTIME EDITS. scriptOpCodeSetRoomTile rewrites room cells after loading (claim C040), so the
    static grid is the room as LOADED, not always as displayed.
  * ENTRY DIRECTION. Templated rooms leave the door you walked through closed in the template
    (claim C047); this decodes at entry_dir=0, so a handful of door cells per templated room may
    differ from any particular visit. It affects door cells only, and the count of templated rooms
    is printed so the exposure is visible.
  * REACHABILITY. A room existing in the table does not mean the player can get to it.
    `reachability.py` answers that; this deliberately does not, because "authored" should cover the
    world as authored data, not as a walk.
  * THE DX RELOCATION. The DX patch moves some room data to banks the base ROM lacks (map $07 ->
    bank $18, issue #47). Run on the base image, map $07 is the base layout; `--rom` accepts the DX
    image too, and the header line says which was read.
"""
from __future__ import annotations

import argparse
import collections
import os
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (map_arg, Rom, RomError, decode_room_tiles, decode_template_room,  # noqa: E402
                     read_map_headers, read_map_rooms, resolve_rom, room_tile_stream,
                     MAP_COUNT, ROOM_TILES)

SHAPES = "data/diorama/shapes.txt"


# ---------------------------------------------------------------- pure logic (selftested)

def unloadable_lines(path):
    """Placement lines the C++ reader will REFUSE, as (line_no, text, why).

    The census counts a cell as authored if a line mentions it. The renderer has its own opinion,
    and when the two disagree the census is the one that lies: 24 `voxel` lines written without
    `h=` made ShapeTable refuse the ENTIRE file — the room loaded 0 of 80 cells authored while this
    tool went on reporting 85.4% of the world covered. A coverage number computed from a file the
    renderer will not load is worse than no number.

    This is a cheap pre-check of the two rules that actually bit, not a second parser:
    metatile_shapes.cpp stays authoritative, and anything it rejects for another reason still shows
    up as a refusal at render time."""
    bad = []
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        return bad
    for no, raw in enumerate(lines, 1):
        body = raw.split("#", 1)[0].split()
        if len(body) < 3:
            continue
        shape, opts = body[2], body[3:]
        keys = {o.split("=", 1)[0] for o in opts if "=" in o}
        if shape == "voxel":
            for need in ("h", "raise"):
                if need not in keys:
                    bad.append((no, raw.strip(), f"a voxel needs {need}="))
        if shape == "flat" and "h" in keys:
            bad.append((no, raw.strip(), "a flat cell cannot take h="))
    return bad


def is_authored(authored, map_id: int, tile: int) -> bool:
    """`authored` is a set of (map, metatile); map -1 is the `*` wildcard row in shapes.txt.

    Kept a named function rather than an inline `in` test so the selftest exercises the SHIPPING
    rule. The wildcard is the whole subtlety: a `*` placement authors a metatile on every map, so a
    census that only checked (map, tile) would under-report authored coverage and send someone to
    re-author tiles that are already done."""
    if authored is None:
        return False
    return (map_id, tile) in authored or (-1, tile) in authored


def rank_unauthored(per_map_counts, authored, limit=None, tileset_of=None):
    """[((tileset, tile), cells, [maps])] for unauthored metatiles, most world-covering first.

    KEYED BY TILESET, NOT BY METATILE INDEX. A metatile index does not mean the same picture on
    every map — the index is into a per-map metatile table, and the 16 maps share only FIVE of
    those (claim C054). Index $11 is walkable (attr $30) on the eleven indoor/cave maps, blocked
    ($c0) on the two overworld maps and $00 on maps $0e/$0f: three different pictures behind one
    number. The first version of this ranking summed them into one row, which would have sent
    someone to author a single shape for three unrelated things.

    `tileset_of` maps map_id -> a hashable tileset key. Without it this falls back to grouping by
    index alone, which is the old wrong behaviour, so callers pass it."""
    cells = collections.Counter()
    maps = collections.defaultdict(set)
    for map_id, counts in per_map_counts.items():
        ts = tileset_of(map_id) if tileset_of else None
        for tile, n in counts.items():
            if not is_authored(authored, map_id, tile):
                cells[(ts, tile)] += n
                maps[(ts, tile)].add(map_id)
    ranked = sorted(cells.items(), key=lambda kv: (-kv[1], kv[0][1]))
    if limit is not None:
        ranked = ranked[:limit]
    return [(key, n, sorted(maps[key])) for key, n in ranked]


def out_of_table(counts, metatile_count):
    """Counter of indices at or past `metatile_count` — i.e. not metatiles of this map at all.

    A named function with ONE definition because the boundary is off-by-one bait: a table of $4a
    entries is indices $00..$49, so $4a is already past it. The selftest first carried its own copy
    of this comparison and a `>=` -> `>` mutation passed clean, which is the same way a selftest
    asserted against a duplicate rather than the shipping rule earlier in this project."""
    return collections.Counter({t: n for t, n in counts.items() if t >= metatile_count})


def authored_cell_share(per_map_counts, authored):
    """(authored_cells, total_cells) over the whole census."""
    good = total = 0
    for map_id, counts in per_map_counts.items():
        for tile, n in counts.items():
            total += n
            if is_authored(authored, map_id, tile):
                good += n
    return good, total


# ---------------------------------------------------------------- the sweep

class MapCensus:
    def __init__(self, header, rooms):
        self.header = header
        self.rooms = rooms
        self.counts = collections.Counter()
        self.decoded = 0
        self.failed = []          # (rx, ry, reason)
        # Indices a room used that lie PAST the map's own declared metatile_count. Not a decode
        # error — the rooms decode fine — but the byte cannot be a metatile of this map, so the
        # cell is not authorable and must not sit in a worklist pretending to be.
        self.over_table = collections.Counter()

    @property
    def room_total(self):
        return self.rooms.width * self.rooms.height


def census_map(rom, header, entry_dir=0):
    """Decode every room of one map. A room that will not decode is RECORDED, never skipped —
    a census that silently drops what it cannot read reports a smaller world as a complete one."""
    rooms = read_map_rooms(rom, header)
    mc = MapCensus(header, rooms)
    for ry in range(rooms.height):
        for rx in range(rooms.width):
            try:
                if rooms.encoding == 0:
                    grid = decode_room_tiles(rom, header.room_bank,
                                             room_tile_stream(rom, header, rooms, rx, ry),
                                             rooms.rle_size)
                else:
                    grid = decode_template_room(rom, header, rooms, rx, ry, entry_dir)
            except (RomError, IndexError, ValueError) as exc:
                mc.failed.append((rx, ry, f"{type(exc).__name__}: {exc}"))
                continue
            if len(grid) != ROOM_TILES:
                mc.failed.append((rx, ry, f"decoded {len(grid)} cells, expected {ROOM_TILES}"))
                continue
            mc.decoded += 1
            mc.counts.update(grid)
    mc.over_table = out_of_table(mc.counts, header.metatile_count)
    return mc


def sweep(rom, only_map=None, entry_dir=0):
    headers = read_map_headers(rom)
    out = {}
    header_failures = []
    for h in headers:
        if only_map is not None and h.index != only_map:
            continue
        try:
            out[h.index] = census_map(rom, h, entry_dir)
        except (RomError, IndexError, ValueError) as exc:
            header_failures.append((h.index, f"{type(exc).__name__}: {exc}"))
    return out, header_failures


# ---------------------------------------------------------------- reporting

def tileset_key(header):
    """What actually decides which pictures a map's metatile indices name. Two maps with the same
    tuple share one metatile table and one graphics set, so an authoring decision made for one is
    literally the same decision for the other."""
    return (header.metatile_addr, header.metatile_count, header.gfx_bank, header.gfx_addr)


# THE DISASSEMBLY NAMES ALL FIVE, so none of these is a guess. src/data/map/headers.asm writes each
# MAP_HEADER with its tileset symbol: tilesetGfxOutdoor/metatilesOutdoor, ...Indoor, ...Title,
# ...Caves and ...Town. This used to call $43b0 "outdoor-b" — a placeholder invented while grouping
# maps by address, for a set the ROM had already named TOWN. Reading the header table would have
# said so, which is the cheaper move than inventing a name and is why these are cited now.
TILESET_NAMES = {0x40b0: "outdoor", 0x43b0: "town", 0x46b0: "indoor",
                 0x4938: "caves", 0x4c1a: "title"}

# Not walkable world. Map $07 carries the TITLE tileset, and the in-game minimap does not use its
# rooms at all — drawMinimap (bank00:$0de6) walks an 8x8 grid of the CURRENT map calling
# checkRoomVisited, while bank01:$42b2 borrows only the first 16 tiles of tilesetGfxTitle as blanks.
# So its 2560 cells are not a place the player stands, and counting them in "the world" understates
# how much of the actual world is authored.
NON_WORLD_TILESETS = {"title"}


def tileset_name(key):
    addr, count, _gb, _ga = key
    return TILESET_NAMES.get(addr, f"${addr:04x}")


def report(maps, header_failures, authored, shapes_path, is_dx, worklist, out=print):
    out(f"== WORLD CENSUS  (from the ROM alone — no emulator, no harvest, no explorer)")
    out(f"   image: {'DX' if is_dx else 'base'}    maps swept: {len(maps)} of {MAP_COUNT}"
        f"    placement table: {shapes_path if authored is not None else 'MISSING'}")
    out("")
    out(f"   {'map':>4}  {'enc':>3}  {'rooms':>7}  {'decoded':>7}  {'failed':>6}  {'cells':>6}  "
        f"{'tiles':>5}  {'authored cells':>14}")
    tot_rooms = tot_dec = tot_fail = tot_cells = 0
    per_map_counts = {}
    for mid in sorted(maps):
        mc = maps[mid]
        per_map_counts[mid] = mc.counts
        cells = sum(mc.counts.values())
        good = sum(n for t, n in mc.counts.items() if is_authored(authored, mid, t))
        pct = f"{100.0 * good / cells:5.1f}%" if cells else "    -"
        out(f"   ${mid:02x}  {mc.rooms.encoding:>3}  {mc.rooms.width:>3}x{mc.rooms.height:<3}"
            f"  {mc.decoded:>7}  {len(mc.failed):>6}  {cells:>6}  {len(mc.counts):>5}  "
            f"{good:>7}/{cells:<6} {pct}")
        tot_rooms += mc.room_total
        tot_dec += mc.decoded
        tot_fail += len(mc.failed)
        tot_cells += cells
    good, total = authored_cell_share(per_map_counts, authored)
    # PLAYABLE WORLD vs the title map, reported apart. See NON_WORLD_TILESETS.
    play = {mid: c for mid, c in per_map_counts.items()
            if tileset_name(tileset_key(maps[mid].header)) not in NON_WORLD_TILESETS}
    pgood, ptotal = authored_cell_share(play, authored)
    out("")
    out(f"   TOTAL: {tot_rooms} room(s) in the tables, {tot_dec} decoded, {tot_fail} FAILED, "
        f"{tot_cells} cells")
    if authored is None:
        out(f"   AUTHORED: unknown — {shapes_path} was not readable, so every 'authored' column "
            f"above is a floor of 0 and means nothing. This is not a world with no authoring.")
    else:
        pct = f"{100.0 * good / total:.1f}%" if total else "n/a"
        out(f"   AUTHORED: {good} of {total} cells ({pct}) have a 3D placement")
        if ptotal != total:
            ppct = f"{100.0 * pgood / ptotal:.1f}%" if ptotal else "n/a"
            out(f"   OF THE PLAYABLE WORLD (excluding the title tileset, which is not a place the "
                f"player stands): {pgood} of {ptotal} cells ({ppct})")

    # FAILURES, in full. A census whose failures are summarised as a count is a census you cannot
    # act on, and a map that fails to decode entirely would otherwise look like a small map.
    if header_failures:
        out("")
        out("   MAPS THAT WOULD NOT DECODE AT ALL (their rooms are absent from every number above):")
        for mid, reason in header_failures:
            out(f"     ${mid:02x}  {reason}")
    any_room_fail = [(mid, maps[mid].failed) for mid in sorted(maps) if maps[mid].failed]
    if any_room_fail:
        out("")
        out("   ROOMS THAT WOULD NOT DECODE (counted as failed, not as empty):")
        for mid, fails in any_room_fail:
            shown = fails[:6]
            for rx, ry, reason in shown:
                out(f"     ${mid:02x} ({rx},{ry})  {reason}")
            if len(fails) > len(shown):
                out(f"     ${mid:02x} ... and {len(fails) - len(shown)} more on this map")

    # THE TILESETS. This is the shape of the authoring job and it is not 16 maps.
    ts_maps = collections.defaultdict(list)
    for mid in sorted(maps):
        ts_maps[tileset_key(maps[mid].header)].append(mid)
    out("")
    out(f"   TILESETS: {len(ts_maps)} metatile table(s) serve these {len(maps)} map(s) — an "
        f"authoring decision is per TILESET, not per map")
    for key, mids in sorted(ts_maps.items(), key=lambda kv: -len(kv[1])):
        addr, count, gb, ga = key
        cells = sum(sum(maps[m].counts.values()) for m in mids)
        out(f"     {tileset_name(key):>10}  08:${addr:04x} x${count:02x}  gfx {gb:02x}:${ga:04x}  "
            f"{cells:>6} cells  maps {' '.join(f'${m:02x}' for m in mids)}")

    def ts_of(map_id):
        return tileset_key(maps[map_id].header)

    # OUT-OF-TABLE INDICES. Reported before the worklist, because they would otherwise appear in
    # it as large, confident, unauthorable rows.
    over = {mid: maps[mid].over_table for mid in sorted(maps) if maps[mid].over_table}
    if over:
        out("")
        out("   INDICES PAST THE MAP'S OWN METATILE TABLE — these cells are NOT authorable "
            "metatiles and are excluded from the worklist below:")
        for mid, counts in over.items():
            tot_over = sum(counts.values())
            out(f"     ${mid:02x}  table holds ${maps[mid].header.metatile_count:02x}, but "
                f"{tot_over} cell(s) use {len(counts)} higher index/es: "
                + " ".join(f"${t:02x}({n})" for t, n in
                           sorted(counts.items(), key=lambda kv: -kv[1])[:6]))
        out("     Whatever those bytes are, they are not this map's metatiles — authoring them "
            "would be authoring a picture that does not exist.")

    # The worklist must not offer them. Strip before ranking rather than filtering the output, so
    # the 'N distinct pairs cover M cells' total is honest too.
    per_map_counts = {mid: collections.Counter(
                          {t: n for t, n in c.items()
                           if t < maps[mid].header.metatile_count})
                      for mid, c in per_map_counts.items()}

    if authored is not None:
        ranked = rank_unauthored(per_map_counts, authored, worklist, ts_of)
        out("")
        out(f"== AUTHORING WORKLIST — unauthored metatiles, by how many CELLS OF THE WORLD they "
            f"cover")
        if not ranked:
            out(f"   nothing unauthored across {total} cells — every metatile the world uses has a "
                f"placement.")
        else:
            unauth_cells = total - good
            allrows = rank_unauthored(per_map_counts, authored, None, ts_of)
            out(f"   {len(allrows)} distinct (tileset, metatile) pair(s) cover {unauth_cells} "
                f"cell(s); top {len(ranked)} shown")
            out(f"   {'tileset':>10} {'tile':>5}  {'cells':>6}  {'% world':>7}  maps to write it on")
            for (ts, tile), n, mids in ranked:
                share = 100.0 * n / total if total else 0.0
                out(f"   {tileset_name(ts) if ts else '?':>10} ${tile:02x}  {n:>6}  {share:6.2f}%  "
                    f"{' '.join(f'${m:02x}' for m in mids)}")

    templated = [mid for mid in sorted(maps) if maps[mid].rooms.encoding != 0]
    out("")
    out(f"   blind spots: this counts metatile INDICES, not what they depict (claim C022); it is "
        f"the room as LOADED, before script edits (C040);")
    out(f"   {len(templated)} templated map(s) "
        f"({' '.join(f'${m:02x}' for m in templated) or 'none'}) decode at entry_dir=0, so their "
        f"door cells may differ from a given visit (C047);")
    out(f"   and a room existing in the table is not a claim that the player can reach it — that is "
        f"reachability.py's question.")


# ---------------------------------------------------------------- selftest

def selftest() -> int:
    """Run every rule against BOTH classes. No ROM needed: the logic under test is the authoring
    match and the ranking, and those are the parts that decide what a person is told to go build."""
    fails = []

    # --- the wildcard, both directions
    authored = {(3, 0x10), (-1, 0x20)}
    if not is_authored(authored, 3, 0x10):
        fails.append("a metatile authored for its own map read as UNAUTHORED")
    if is_authored(authored, 4, 0x10):
        fails.append("a map-3 placement authored a tile on map 4 — placements are per map")
    if not is_authored(authored, 9, 0x20):
        fails.append("a `*` wildcard placement did not author the tile on an arbitrary map; the "
                     "worklist would send someone to re-author tiles that are already done")
    if is_authored(None, 0, 0x20):
        fails.append("a MISSING shapes.txt reported a tile as authored")

    # --- ranking: impact order, not encounter order, and unauthored only
    # Maps 0 and 1 SHARE tileset "A"; map 2 uses "B". Index $30 appears in both tilesets and must
    # NOT be summed across them — that is the defect this keying exists to prevent.
    counts = {0: collections.Counter({0x10: 5, 0x20: 400, 0x30: 50}),
              1: collections.Counter({0x30: 20, 0x40: 1}),
              2: collections.Counter({0x30: 900})}
    ts = {0: "A", 1: "A", 2: "B"}.get
    auth = {(-1, 0x20)}          # the 400-cell tile IS authored and must not appear
    ranked = rank_unauthored(counts, auth, None, ts)
    keys = [k for k, _, _ in ranked]
    if any(t == 0x20 for _, t in keys):
        fails.append("an AUTHORED metatile appeared in the worklist")
    if keys[:1] != [("B", 0x30)]:
        fails.append(f"worklist is not impact-ordered: got {keys}, expected ('B',$30) with 900 "
                     f"cells first — any other order is encounter order, the explorer's bias this "
                     f"tool exists to remove")
    top = {k: (n, m) for k, n, m in ranked}
    if top[("A", 0x30)][0] != 70:
        fails.append(f"cells not summed across maps SHARING a tileset: got "
                     f"{top[('A', 0x30)][0]}, expected 50+20")
    if top[("B", 0x30)][0] != 900:
        fails.append("tileset B's $30 lost its cells")
    if ("A", 0x30) not in top or ("B", 0x30) not in top:
        fails.append("the same index in two DIFFERENT tilesets collapsed into one row — index $11 "
                     "is walkable on the indoor maps and blocked on the overworld, so this would "
                     "prescribe one shape for unrelated pictures (claim C054)")
    if top[("A", 0x30)][1] != [0, 1]:
        fails.append(f"the maps a tile appears on were lost: {top[('A', 0x30)][1]}")
    if rank_unauthored(counts, auth, 1, ts) != ranked[:1]:
        fails.append("--worklist limit did not truncate the ranking")

    good, total = authored_cell_share(counts, auth)
    if (good, total) != (400, 1376):
        fails.append(f"authored share wrong: {good}/{total}, expected 400/1376")
    # A census with NO authoring must report 0 authored and the full total, never 0/0.
    if authored_cell_share(counts, set()) != (0, 1376):
        fails.append("an empty placement table did not report the full cell denominator")

    # --- out-of-table indices: census_map must flag them, and only them
    class _H:
        index, metatile_count = 0, 0x4a
    class _R:
        width = height = 1
        encoding = 0
    over = out_of_table(collections.Counter({0x10: 3, 0x49: 1, 0x4a: 5, 0x7f: 90}), 0x4a)
    if set(over) != {0x4a, 0x7f}:
        fails.append(f"out-of-table detection wrong: {sorted(over)}; a $4a-entry table is indices "
                     f"$00..$49, so $4a IS past it and $49 is not — this is the off-by-one")
    if over[0x7f] != 90:
        fails.append("out-of-table cells were not counted, so the report would understate them")

    # --- a failed room is COUNTED, never dropped
    mc = MapCensus(type("H", (), {"index": 0})(), type("R", (), {"width": 2, "height": 1,
                                                                 "encoding": 0})())
    mc.failed.append((1, 0, "synthetic"))
    if mc.room_total != 2 or mc.decoded != 0 or len(mc.failed) != 1:
        fails.append("MapCensus lost a failed room; failures must stay visible against the total")

    # --- loadability pre-check, both directions, against a real temp file
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        good = os.path.join(td, "good.txt")
        with open(good, "w") as fh:
            fh.write("* $04 voxel h=1.15 raise=0,1,2,3  # wall\n"
                     "03 $00 flat                       # floor\n"
                     "0d $2c upright h=0.6              # a sign\n"
                     "# comment only\n\n")
        if unloadable_lines(good):
            fails.append(f"a VALID placement file was called unloadable: "
                         f"{unloadable_lines(good)} — this would refuse every census run")
        bad = os.path.join(td, "bad.txt")
        with open(bad, "w") as fh:
            fh.write("00 $30 voxel raise=0,1,2,3\n"      # no h=
                     "00 $31 voxel h=1.0\n"               # no raise=
                     "00 $32 flat h=1.0\n")               # flat cannot take h
        got = {n for n, _, _ in unloadable_lines(bad)}
        if got != {1, 2, 3}:
            fails.append(f"the loadability check missed some invalid lines: flagged {sorted(got)}, "
                         f"expected all three — a voxel without h= made the renderer refuse the "
                         f"WHOLE file while this tool reported 85.4% coverage")

    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: authoring match (own-map / wrong-map / wildcard / no-table), impact ordering, "
          f"cross-map summing, share denominators and failure accounting "
          f"({15 - len(fails)}/15 groups passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None,
                    help="image to read. DEFAULT IS THE DX IMAGE ($FFA_DX_ROM, then "
                         "data/generated/ffa-dx.gbc) because DX is what the port targets; passing "
                         "the base ROM works but says so loudly.")
    ap.add_argument("--shapes", default=SHAPES)
    ap.add_argument("--map", type=map_arg, default=None,
                    help="census one map only; HEX map number, e.g. 0e")
    ap.add_argument("--entry-dir", type=lambda s: int(s, 0), default=0,
                    help="entry direction for templated rooms (claim C047)")
    ap.add_argument("--worklist", type=int, default=20,
                    help="how many unauthored metatiles to list (0 = all)")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()

    if args.selftest:
        return selftest()

    # REFUSE rather than emit an empty world. A census of a ROM that is not there must not print
    # tidy zeroes; that reads as "the world is empty", which is a finding, and it would be false.
    if args.rom is not None and not pathlib.Path(args.rom).is_file():
        print(f"world_census: {args.rom} does not exist. Refusing — this searched NOTHING.",
              file=sys.stderr)
        return 2
    try:
        rom, path, note = resolve_rom(args.rom)
    except RomError as exc:
        print(f"world_census: {exc}", file=sys.stderr)
        return 2
    if note:
        print(f"world_census: {note}", file=sys.stderr)

    authored = None
    try:
        sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
        from coverage import authored_metatiles        # noqa: E402  (shared with tools/coverage.py)
        authored = authored_metatiles(args.shapes)
    except Exception as exc:                            # noqa: BLE001
        print(f"world_census: could not read {args.shapes} ({exc}) — authoring columns will say so",
              file=sys.stderr)

    # REFUSE to report coverage over a file the renderer will not load.
    bad = unloadable_lines(args.shapes)
    if bad:
        print(f"world_census: {len(bad)} placement line(s) would make the renderer REFUSE "
              f"{args.shapes}. Every coverage number below would describe a file the game cannot "
              f"load, so this is an error, not a warning:", file=sys.stderr)
        for no, text, why in bad[:8]:
            print(f"  line {no}: {why} — {text}", file=sys.stderr)
        if len(bad) > 8:
            print(f"  ... and {len(bad) - 8} more", file=sys.stderr)
        return 2

    maps, header_failures = sweep(rom, args.map, args.entry_dir)
    if not maps:
        print(f"world_census: no map decoded"
              f"{f' for --map {args.map:#04x}' if args.map is not None else ''}. Refusing to call "
              f"that a census.", file=sys.stderr)
        for mid, reason in header_failures:
            print(f"  ${mid:02x}  {reason}", file=sys.stderr)
        return 2
    report(maps, header_failures, authored, args.shapes, rom.is_dx,
           None if args.worklist == 0 else args.worklist)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
