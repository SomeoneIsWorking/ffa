#!/usr/bin/env python3
"""A contact sheet of one map's metatiles, for AUTHORING data/diorama/shapes.txt.

    tools/extract/metatile_sheet.py --rom <path> --map 0e --png scratch/sheet-0e.png
    tools/extract/metatile_sheet.py --selftest

WHY THIS EXISTS. shapes.txt says what each metatile DEPICTS — a pot, a wall, a patch of floor —
because the ROM does not: it carries two passability bits and no shape. That judgement can only be
made by looking at the picture. Until now the only way to look was to render a whole room and work
backwards from where a tile appeared, which is why 6 of 16 maps have nothing authored and the
overworld has 8 of 53.

So: every metatile of a map, at a readable scale, each labelled with its own index, the class the
collision rule puts it in, and whether shapes.txt already places it. Authoring a map becomes
"open the sheet, write a line for each UNAUTHORED cell".

COLOUR. With --dx-image and --room it draws each metatile in the colours the DX game would use in
that room, derived from the ROM (claims C036-C038: the room number picks a palette block in bank
$10 and an attribute page in bank $12). A sheet could not state colour before, because a metatile's
palette is a property of the ROOM and not of the tile — which is why the room is a required
argument here rather than a global. Without those two flags it falls back to the four DMG shades.

WHAT IT CANNOT SHOW. A metatile's picture is the top-down view ONLY: whether the thing is tall is
exactly the judgement being made, and nothing here can settle it.
"""
from __future__ import annotations

import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from dump_room import SHADES, dx_colour, write_png  # noqa: E402
from ffa_rom import (Rom, RomError, decode_room_tiles, decode_template_room, decode_tile,
                     read_map_headers, read_map_rooms, read_metatiles, resolve_rom,
                     room_tile_stream)  # noqa: E402

REPO = pathlib.Path(__file__).resolve().parents[2]
SHAPES = REPO / "data" / "diorama" / "shapes.txt"
HARVESTS = [REPO / "scratch" / "harvest", REPO / "tests" / "fixtures"]

CELL, PAD, SCALE = 16, 6, 3          # metatile px, gap, magnification
COLS = 8

# A 3x5 stamp per glyph, enough for "$0a  voxel" style labels without a font dependency.
GLYPHS = {
    "0": ("111", "101", "101", "101", "111"), "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"), "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"), "5": ("111", "100", "111", "001", "111"),
    "6": ("111", "100", "111", "101", "111"), "7": ("111", "001", "010", "010", "010"),
    "8": ("111", "101", "111", "101", "111"), "9": ("111", "101", "111", "001", "111"),
    "a": ("111", "101", "111", "101", "101"), "b": ("110", "101", "110", "101", "110"),
    "c": ("111", "100", "100", "100", "111"), "d": ("110", "101", "101", "101", "110"),
    "e": ("111", "100", "111", "100", "111"), "f": ("111", "100", "111", "100", "100"),
    "$": ("011", "110", "011", "110", "010"), "*": ("101", "010", "101", "000", "000"),
    "-": ("000", "000", "111", "000", "000"), " ": ("000", "000", "000", "000", "000"),
}


def draw_text(px, x0, y0, text, colour):
    for i, ch in enumerate(text):
        g = GLYPHS.get(ch)
        if g is None:
            continue
        for r, row in enumerate(g):
            for c, on in enumerate(row):
                if on == "1":
                    yy, xx = y0 + r, x0 + i * 4 + c
                    if 0 <= yy < len(px) and 0 <= xx < len(px[0]):
                        px[yy][xx] = colour


def authored_metatiles(path: pathlib.Path):
    """{(map_or_None, metatile): placement} from shapes.txt. A map of None means the '*' wildcard.

    Parsed loosely ON PURPOSE — this only decides whether a cell is annotated as already done, and
    src/world/metatile_shapes.cpp is the strict parser that the renderer actually uses. A
    disagreement here shows as a wrong hint on a picture, not as a wrong drawing."""
    out = {}
    if not path.is_file():
        return out, False
    skipped = []
    for line in path.read_text().splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) < 3:
            continue
        m, mt, placement = parts[0], parts[1], parts[2]
        try:
            # `02,04,05,06 $28 ...` names every map sharing one tileset. Splitting on commas is
            # not optional politeness: int("02,04", 16) raises, the old `continue` swallowed it,
            # and 176 real placements read as absent — the census reported map $00 falling from
            # 94.7% to 41.3% authored purely because this parser could not read the file.
            maps = [None] if m == "*" else [int(tok, 16) for tok in m.split(",")]
            ti = int(mt.lstrip("$"), 16)
        except ValueError:
            skipped.append(line)
            continue
        for mi in maps:
            out[(mi, ti)] = placement
    if skipped:
        print(f"  warning: {len(skipped)} placement line(s) in {path} could not be parsed and are "
              f"being IGNORED — they will look unauthored here. First: {skipped[0]!r}",
              file=sys.stderr)
    return out, True


def used_metatiles_static(rom, header):
    """Which metatile indices actually appear in this map's rooms — ALL of them, from the ROM.

    This replaces a harvest scan that asked the same question of "rooms anyone has WALKED". The
    intent was right (a map's table holds every metatile the map COULD use, a room places 80, and
    authoring the whole table is mostly waste) but the evidence was whatever a play session happened
    to reach. The ROM answers it exactly: decode every room of the map and count. Returns
    (Counter metatile -> cells, rooms_decoded).

    The difference is not cosmetic. On map $00 the harvest scan reported 53 metatiles used and "0
    UNPLACED — the real work" while metatile $11 alone covers 2232 unauthored cells of the outdoor
    tileset: the tile was simply never walked past. A worklist sourced from where someone walked
    reports "nothing to do" for the parts of the world nobody has visited."""
    from world_census import census_map
    mc = census_map(rom, header)
    return mc.counts, mc.decoded


def used_metatiles_harvested(map_id):
    """Kept only to SHOW the gap: which indices appear in rooms anyone walked. Not the authority.

    THIS IS THE DIFFERENCE BETWEEN 25 AND 128. A map's table holds every metatile the map could
    use; a room places 80 of them and most maps never place most of the table. Authoring the whole
    table would be mostly waste on pictures no player has seen, so the sheet marks what is reachable
    evidence and what is speculative.

    Returns (set, rooms_seen). An EMPTY set with rooms_seen == 0 means nobody has walked this map,
    which is a fact about the harvest, not about the map — the caller must say so."""
    used, rooms = set(), 0
    for d in HARVESTS:
        if not d.is_dir():
            continue
        for path in sorted(d.glob("*.txt")):
            for line in path.read_text().splitlines():
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                body = line.partition("|")[0].split()
                if len(body) < 83:
                    continue
                try:
                    if int(body[0], 16) != map_id:
                        continue
                    rooms += 1
                    used.update(int(x, 16) for x in body[3:83])
                except ValueError:
                    continue
    return used, rooms


def build_sheet(rom, header, authored, used, colour=None, colour_for=None):
    """`colour_for(metatile_index)` returns that tile's own (palette, page), so each metatile is
    drawn in the colours of a room it ACTUALLY appears in.

    A DX palette is a property of the ROOM (claims C036-C038): the room number selects the palette
    block and the per-tile page. Colouring a whole sheet from one room therefore paints every
    metatile that room does not contain in a palette the game never uses for it. That is not a
    cosmetic flaw on a sheet whose entire job is judging what a picture DEPICTS — several outdoor-b
    tiles rendered as flat black under a borrowed palette. `colour` stays as the single-room
    fallback for tiles that appear in no room at all."""
    tiles = read_metatiles(rom, header)
    if not tiles:
        raise RomError(f"map ${header.index:02x} decoded ZERO metatiles")

    label_h = 7
    cw, ch = CELL + PAD * 2, CELL + PAD * 2 + label_h
    rows = (len(tiles) + COLS - 1) // COLS
    w, h = COLS * cw, rows * ch
    px = [[1] * w for _ in range(h)]     # shade 1 background, so white artwork reads against it
    # Which palette each pixel belongs to. Parallel to px, because a metatile's four tiles can each
    # sit in a different palette and one colour per cell would be a guess.
    pal = [[None] * w for _ in range(h)]
    # The PALETTE each pixel is drawn from, recorded alongside the slot: different metatiles on one
    # sheet now come from different rooms, so a single sheet-wide palette is no longer enough.
    pgrid = [[None] * w for _ in range(h)]

    for i, mt in enumerate(tiles):
        cx, cy = (i % COLS) * cw + PAD, (i // COLS) * ch + PAD
        for quad, tile_index in enumerate(mt.tiles):
            tile = decode_tile(rom, header.gfx_bank, header.gfx_addr + tile_index * 16)
            ox, oy = cx + (quad % 2) * 8, cy + (quad // 2) * 8
            for y in range(8):
                for x in range(8):
                    px[oy + y][ox + x] = tile[y * 8 + x]
                    use = (colour_for(i) if colour_for else None) or colour
                    if use:
                        pal[oy + y][ox + x] = use[1][tile_index]
                        pgrid[oy + y][ox + x] = use[0]

        word = mt.attr_a | (mt.attr_b << 8)
        # The class the collision rule puts it in — src/world/collision.h's land_class.
        bits = word & 0x30
        cls = "-" if bits == 0x30 else ("*" if bits else "")
        done = (header.index, i) in authored or (None, i) in authored
        seen = i in used
        # Dark label = authored. A leading '*' on the index marks a metatile that real play has
        # actually placed; the rest are in the table but nobody has stood in front of them.
        mark = "*" if seen else " "
        draw_text(px, cx, cy + CELL + 2, f"{mark}${i:02x}{cls}", 3 if done else 0)

    # Magnify last, so the glyphs stay crisp blocks rather than being drawn at 1px and blurred.
    big = []
    for y, row in enumerate(px):
        out = bytearray()
        for x, v in enumerate(row):
            slot = pal[y][x]
            pl = pgrid[y][x]
            rgb = pl[slot * 4 + v] if (pl is not None and slot is not None) else SHADES[v]
            out.extend(bytes(rgb) * SCALE)
        for _ in range(SCALE):
            big.append(bytes(out))
    return big, w * SCALE, h * SCALE, len(tiles)


def selftest():
    """Prove the sheet can distinguish authored from not, and that a glyph actually marks pixels.

    Without this the tool's whole output could be a grid of identical unlabelled squares and look
    plausible — the labels are the entire point, and they are the part with no other check."""
    fails = []
    px = [[0] * 40 for _ in range(10)]
    draw_text(px, 0, 0, "$0e", 3)
    if not any(v == 3 for row in px for v in row):
        fails.append("draw_text marked NO pixels — every label would be invisible")
    blank = [[0] * 40 for _ in range(10)]
    draw_text(blank, 0, 0, "   ", 3)
    if any(v == 3 for row in blank for v in row):
        fails.append("draw_text marked pixels for spaces — it is not reading the glyph table")

    a, ok = authored_metatiles(SHAPES)
    if ok and not a:
        fails.append(f"{SHAPES} exists but parsed to ZERO placements")
    if ok and a:
        # Every authored key must be usable as a lookup, or the 'done' marking is silently always
        # false and the sheet says nothing is authored anywhere.
        k = next(iter(a))
        if len(k) != 2:
            fails.append(f"authored key shape is {k!r}, not (map, metatile)")
    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: glyphs mark and blanks do not; shapes.txt parsed to {len(a)} placement(s) "
          f"({2 - len(fails)}/2 assertions passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None,
                    help="image to read; DEFAULTS TO THE DX IMAGE ($FFA_DX_ROM, then "
                         "data/generated/ffa-dx.gbc). DX is the target.")
    ap.add_argument("--map", help="hex map index, e.g. 0e")
    ap.add_argument("--png")
    ap.add_argument("--dx-image", default=None,
                    help="DX-patched image for COLOUR; defaults to the image --rom resolved "
                         "to when that is already DX, so --room alone is enough")
    ap.add_argument("--room", help="X,Y — WHICH ROOM's colours. Required with --dx-image, because "
                                   "a metatile's palette is a property of the room, not the tile")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if args.map is None:
        print("error: --rom and --map are required (or --selftest). RENDERED NOTHING.",
              file=sys.stderr)
        return 2
    if args.rom is not None and not pathlib.Path(args.rom).is_file():
        print(f"error: no ROM at {args.rom}. RENDERED NOTHING.", file=sys.stderr)
        return 2

    try:
        rom, rom_path, note = resolve_rom(args.rom)
    except RomError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    if note:
        print(f"metatile_sheet: {note}", file=sys.stderr)
    # COLOUR COMES FROM DX. When the resolved image already IS the DX one, --room alone is enough;
    # requiring the path twice is how a sheet ends up drawn from the base image by accident.
    if args.room and not args.dx_image and rom.is_dx:
        args.dx_image = str(rom_path)
    headers = read_map_headers(rom)
    idx = int(args.map, 16)
    header = next((h for h in headers if h.index == idx), None)
    if header is None:
        print(f"error: no map ${idx:02x} in {len(headers)} header(s)", file=sys.stderr)
        return 2

    colour = None
    colour_for = None
    if args.dx_image or args.room:
        if not (args.dx_image and args.room):
            print("error: --dx-image and --room go together — the image supplies the tables and "
                  "the room chooses which of them apply. RENDERED NOTHING.", file=sys.stderr)
            return 2
        if not pathlib.Path(args.dx_image).is_file():
            print(f"error: no DX image at {args.dx_image}. RENDERED NOTHING.", file=sys.stderr)
            return 2
        rx, ry = (int(v, 0) for v in args.room.split(","))
        image = pathlib.Path(args.dx_image).read_bytes()
        colour = dx_colour(image, idx, rx, ry)
        # PER-METATILE PALETTES. Find, for each metatile, a room of this map that actually contains
        # it, and colour it from THAT room. Without this every tile absent from --room is painted in
        # a palette the game never uses for it, which is indistinguishable from the tile being dark.
        from world_census import census_map
        rooms_of = {}
        mrooms = read_map_rooms(rom, header)
        for ry_ in range(mrooms.height):
            for rx_ in range(mrooms.width):
                try:
                    grid = (decode_room_tiles(rom, header.room_bank,
                                              room_tile_stream(rom, header, mrooms, rx_, ry_),
                                              mrooms.rle_size)
                            if mrooms.encoding == 0
                            else decode_template_room(rom, header, mrooms, rx_, ry_))
                except (RomError, IndexError, ValueError):
                    continue
                for t in set(grid):
                    rooms_of.setdefault(t, (rx_, ry_))
        cache = {}
        def colour_for(i):
            where = rooms_of.get(i)
            if where is None:
                return None            # in the table but in no room — fall back to --room
            if where not in cache:
                cache[where] = dx_colour(image, idx, where[0], where[1])
            return cache[where]
        print(f"  palettes: {len(rooms_of)} metatile(s) coloured from a room that contains them "
              f"({len(set(rooms_of.values()))} distinct room palette(s)); "
              f"{sum(1 for i in range(header.metatile_count) if i not in rooms_of)} appear in no "
              f"room and use --room's palette as a fallback")

    authored, found = authored_metatiles(SHAPES)
    used_counts, rooms_decoded = used_metatiles_static(rom, header)
    used = set(used_counts)
    harvested, rooms_seen = used_metatiles_harvested(idx)
    rows, w, h, n = build_sheet(rom, header, authored, used, colour, colour_for)
    is_done = lambda i: (idx, i) in authored or (None, i) in authored   # noqa: E731
    done = sum(1 for i in range(n) if is_done(i))
    used_todo = sorted(i for i in used if not is_done(i))
    out = pathlib.Path(args.png or f"scratch/metatiles-{idx:02x}.png")
    write_png(out, rows, w, h)
    print(f"map ${idx:02x}: {n} metatile(s) in the table, {done} placed in shapes.txt -> {out}")
    # THE WORKLIST IS FROM THE ROM, every room of the map, not from where anyone walked.
    todo_by_cells = sorted(used_todo, key=lambda i: -used_counts[i])
    cells_todo = sum(used_counts[i] for i in used_todo)
    print(f"  {len(used)} metatile(s) appear in this map's {rooms_decoded} room(s), decoded from "
          f"the ROM; {len(used_todo)} are UNPLACED and cover {cells_todo} cell(s) — the real work, "
          f"biggest first:")
    print("    " + " ".join(f"${i:02x}({used_counts[i]})" for i in todo_by_cells[:20])
          + (" ..." if len(todo_by_cells) > 20 else ""))
    # And what the harvest would have told you, so the gap is visible rather than argued.
    missed = sorted(i for i in used_todo if i not in harvested)
    print(f"  (a harvest-driven sheet saw {len(harvested)} of these in {rooms_seen} walked "
          f"room-visit(s) and would have hidden {len(missed)} unplaced metatile(s) covering "
          f"{sum(used_counts[i] for i in missed)} cell(s))")
    if not found:
        print(f"  note: no shapes.txt at {SHAPES}, so NOTHING is marked as done — that is a "
              f"missing file, not an unauthored map.")
    print("  label: $index, then '-' fully walkable / '*' half-tile / nothing = door-or-wall. "
          "Dark label = already placed.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RomError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
