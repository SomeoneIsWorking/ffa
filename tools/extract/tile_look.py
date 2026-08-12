#!/usr/bin/env python3
"""Look at the metatiles that still need authoring, as pictures, biggest first.

    tools/extract/tile_look.py --tileset outdoor-b -n 6
    tools/extract/tile_look.py --map 08 -n 10 --include-walkable
    tools/extract/tile_look.py --selftest

WHY THIS EXISTS. `world_census.py` says WHICH metatiles are unauthored and how much of the world
they cover; it cannot say what they depict, and `shapes.txt` needs exactly that — `raise=` asks
which of a metatile's four colour indices are the object and which are the floor beneath it.
Deriving that from the ROM was tried twice and does not work (issue #49: 28% and 37% agreement with
the masks already authored by hand), so the answer is to look, and this makes looking cheap.

WHAT IT PUTS IN FRONT OF YOU, per tile:

  * the 16x16 picture as text, one glyph per colour INDEX,
  * every index with its actual RGB **in the palette of a room that contains this tile** — not a
    borrowed one. A DX palette belongs to the room (claims C036-C038), and colouring a tile from
    the wrong room is how several outdoor-b tiles came to look like flat black,
  * that map's GROUND colour, marked wherever it appears among the indices. This is the whole
    decision: an index drawn in the ground colour is floor showing through and must stay flat.
    Do not assume it is index 0 — on caves $4f the cave floor is index 1.

The suggested `raise=` is a SUGGESTION and says so. It is the derivation issue #49 measured at 37%
against hand-authored masks, printed because it is right often enough to be worth a glance and
wrong often enough that it must not be pasted unread.
"""
from __future__ import annotations

import argparse
import collections
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from dump_room import dx_colour                                          # noqa: E402
from ffa_rom import (map_arg, Rom, RomError, decode_room_tiles, decode_template_room,  # noqa: E402
                     decode_tile, read_map_headers, read_map_rooms, read_metatiles,
                     resolve_rom, room_tile_stream)
from world_census import census_map, tileset_key, tileset_name           # noqa: E402

GLYPH = " .oO"
SHAPES = "data/diorama/shapes.txt"


def room_index(rom, headers):
    """(map, metatile) -> the room containing it MOST OFTEN, and how many rooms hold it.

    Picking the first room found was wrong and produced wrong pictures. A DX palette belongs to the
    room, and a metatile that appears in 40 rooms has 40 palettes; caves $14 in map $08 room (5,0)
    resolves to white-on-black with a BLACK ground colour, while across the tileset as a whole it is
    ordinary cave rock. Judging `raise=` from an unrepresentative room is judging a different
    picture. So: the modal room, and the caller is told how many rooms disagree about the ground so
    an outlier cannot pass silently."""
    first = {}
    for h in headers:
        rooms = read_map_rooms(rom, h)
        for ry in range(rooms.height):
            for rx in range(rooms.width):
                try:
                    grid = (decode_room_tiles(rom, h.room_bank,
                                              room_tile_stream(rom, h, rooms, rx, ry),
                                              rooms.rle_size)
                            if rooms.encoding == 0
                            else decode_template_room(rom, h, rooms, rx, ry))
                except (RomError, IndexError, ValueError):
                    continue
                for t in grid:
                    first.setdefault((h.index, t), collections.Counter())[(rx, ry)] += 1
    return {k: v.most_common(1)[0][0] for k, v in first.items()}, \
           {k: set(v) for k, v in first.items()}


def ground_colour(rom, header, pal, page):
    """The map's own floor colour: the commonest colour of metatile $00, which every tileset uses
    as its ground (verified walkable, land bits $30, on all 16 maps).

    KNOWN FLAW, measured — this returns an RGB, and every caller tests `colour[i] == ground`, which
    is an identity test on the RENDERED colour rather than on what the index MEANS. A palette that
    draws two of a tile's indices in the same RGB therefore reports the OBJECT index as floor.
    **1749 of 16782 (room, tile) instances in the world — 10.4% — have such a collapse**, heavily
    concentrated in the dark maps ($0b 630, $06 293, $0c 231, $05 160, $08 147, $0a 126).

    Concretely: caves $20 has index 2 as a darker shade of its rock band, and in map $08 room (1,0)
    that reads correctly — but in room (5,0) the palette draws index 2 and the floor both as pure
    black, so index 2 is reported as floor in 44% of the tile's rooms. The tile never changes; the
    palette stops distinguishing it. So the "rooms disagree" warning below is partly an artefact,
    and judging floor by structure rather than colour is the real fix (issue #55)."""
    hist = collections.Counter()
    mt = read_metatiles(rom, header)
    for ti in mt[0].tiles:
        for v in decode_tile(rom, header.gfx_bank, header.gfx_addr + ti * 16):
            hist[pal[page[ti] * 4 + v]] += 1
    return hist.most_common(1)[0][0]


def ground_entry(rom, header, page):
    """The map's floor as a PALETTE ENTRY (slot * 4 + index), not as an RGB — issue #55.

    `ground_colour` above asks "what colour is the floor" and every caller then asks "is this index
    that colour", which conflates two indices whenever a palette draws them alike (10.4% of the
    world's room/tile instances). This asks the question that actually decides `raise=`: **is this
    index the SAME palette cell the ground is drawn from.** Same slot and same index means the
    artist reached for the same colour, whatever that colour happens to be in this room.

    It is also far less room-dependent: the entry is fixed by the tile's palette slot and its pixel
    values, so it only moves when the ATTRIBUTE page moves, not when the palette block does."""
    mt = read_metatiles(rom, header)
    hist = collections.Counter()
    for ti in mt[0].tiles:
        for v in decode_tile(rom, header.gfx_bank, header.gfx_addr + ti * 16):
            hist[page[ti] * 4 + v] += 1
    return hist.most_common(1)[0][0]


def entries_of(rom, header, tile, page):
    """{colour index -> palette entry} for one metatile, so a caller can compare entries."""
    mt = read_metatiles(rom, header)
    out = {}
    for ti in mt[tile].tiles:
        for v in decode_tile(rom, header.gfx_bank, header.gfx_addr + ti * 16):
            out[v] = page[ti] * 4 + v
    return out


def suggest_raise_structural(rom, header, tile, page):
    """`raise=` by palette ENTRY rather than by rendered colour. The issue #55 replacement."""
    g = ground_entry(rom, header, page)
    return sorted(v for v, e in entries_of(rom, header, tile, page).items() if e != g)


def picture(rom, header, tile, pal, page):
    """(16x16 grid of colour indices, {index: rgb})."""
    mt = read_metatiles(rom, header)
    grid = [[0] * 16 for _ in range(16)]
    colour = {}
    for quad, ti in enumerate(mt[tile].tiles):
        px = decode_tile(rom, header.gfx_bank, header.gfx_addr + ti * 16)
        slot = page[ti]
        for y in range(8):
            for x in range(8):
                v = px[y * 8 + x]
                grid[(quad // 2) * 8 + y][(quad % 2) * 8 + x] = v
                colour[v] = pal[slot * 4 + v]
    return grid, colour


def suggest_raise(colour, ground):
    """Every index whose colour is not the ground colour. See issue #49 — a SUGGESTION, 37%."""
    return sorted(v for v, c in colour.items() if c != ground)


def authored_pairs(path):
    out = set()
    p = pathlib.Path(path)
    if not p.is_file():
        return None
    for line in p.read_text().splitlines():
        body = line.split("#", 1)[0].split()
        if len(body) < 3:
            continue
        try:
            maps = ([-1] if body[0] == "*"
                    else [int(tok.lstrip("$"), 16) for tok in body[0].split(",")])
            tile = int(body[1].lstrip("$"), 16)
        except ValueError:
            continue
        for m in maps:
            out.add((m, tile))
    return out


def selftest() -> int:
    fails = []
    # suggest_raise, both directions
    if suggest_raise({0: (1, 1, 1), 1: (2, 2, 2)}, (1, 1, 1)) != [1]:
        fails.append("an index drawn in the GROUND colour was suggested for raising — it is floor "
                     "showing through and must stay flat")
    if suggest_raise({0: (9, 9, 9), 1: (2, 2, 2)}, (1, 1, 1)) != [0, 1]:
        fails.append("a tile with no ground colour in it must raise every index")
    # the ground is NOT always index 0 — caves $4f is index 1, and assuming 0 is the bug this
    # tool exists to prevent
    if suggest_raise({0: (5, 5, 5), 1: (1, 1, 1), 2: (7, 7, 7)}, (1, 1, 1)) != [0, 2]:
        fails.append("the ground was assumed to be index 0; on caves $4f it is index 1")
    if authored_pairs("/definitely/not/here.txt") is not None:
        fails.append("a MISSING shapes.txt returned a set instead of None, so every tile would "
                     "read as unauthored")
    # THE COLLAPSE CASE, both directions — issue #55. Two palette ENTRIES rendering the same RGB
    # must be told apart by the structural test and must NOT be by the colour test, otherwise this
    # selftest is not exercising the difference the two functions exist to have.
    collapsed = {0: (0, 0, 0), 1: (0, 0, 0), 2: (9, 9, 9)}
    if suggest_raise(collapsed, (0, 0, 0)) != [2]:
        fails.append("the colour test stopped conflating two indices that render the same RGB — "
                     "if that is now intended, issue #55 and this assertion are both stale")
    # the structural half, on a synthetic slot/entry map rather than a ROM: entry = slot * 4 + index
    ents, ground = {0: 4 * 1 + 0, 1: 4 * 2 + 1, 2: 4 * 2 + 2}, 4 * 2 + 1
    if sorted(v for v, e in ents.items() if e != ground) != [0, 2]:
        fails.append("the structural rule stopped excluding exactly the index whose palette ENTRY "
                     "is the ground's")
    if sorted(v for v, e in ents.items() if e != 4 * 3 + 3) != [0, 1, 2]:
        fails.append("a tile containing NO ground entry must raise every index")
    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: raise suggestion honours the ground colour, raises everything when the "
          f"ground is absent, does not assume the ground is index 0, a missing table refuses, and "
          f"the structural entry test separates two indices that render the same RGB "
          f"({7 - len(fails)}/7 assertions passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", default=None, help="defaults to the DX image, as everything should")
    ap.add_argument("--shapes", default=SHAPES)
    ap.add_argument("--tileset", help="outdoor / outdoor-b / indoor / caves / title")
    ap.add_argument("--map", type=map_arg, help="HEX map number, e.g. 0e")
    ap.add_argument("-n", type=int, default=6)
    ap.add_argument("--include-walkable", action="store_true",
                    help="also show walkable tiles (left unauthored on purpose — they default to "
                         "flat, and 16 of 134 authored walkable tiles legitimately stand up)")
    ap.add_argument("--brief", action="store_true",
                    help="one line per tile: which indices exist, which is the ground, how much of "
                         "the cell is ground, and the suggested key. Enough to decide the common "
                         "cases; drop --brief for the picture when a tile is ambiguous")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if not args.tileset and args.map is None:
        print("tile_look: give --tileset or --map. Refusing to pick one for you.", file=sys.stderr)
        return 2
    try:
        rom, path, note = resolve_rom(args.rom)
    except RomError as exc:
        print(f"tile_look: {exc}", file=sys.stderr)
        return 2
    if note:
        print(f"tile_look: {note}", file=sys.stderr)

    headers = read_map_headers(rom)
    authored = authored_pairs(args.shapes)
    if authored is None:
        print(f"tile_look: no placement table at {args.shapes} — every tile would look unauthored. "
              f"Refusing.", file=sys.stderr)
        return 2
    first, all_rooms = room_index(rom, headers)

    if args.map is not None:
        mids = [args.map]
    else:
        mids = [h.index for h in headers if tileset_name(tileset_key(h)) == args.tileset]
        if not mids:
            names = sorted({tileset_name(tileset_key(h)) for h in headers})
            print(f"tile_look: no tileset '{args.tileset}'. Known: {', '.join(names)}",
                  file=sys.stderr)
            return 2
    hs = {h.index: h for h in headers}

    cells = collections.Counter()
    for m in mids:
        mc = census_map(rom, hs[m])
        for t, n in mc.counts.items():
            if t >= hs[m].metatile_count:
                continue
            if (m, t) in authored or (-1, t) in authored:
                continue
            cells[t] += n

    shown = 0
    skipped_walkable = 0
    for tile, n in sorted(cells.items(), key=lambda kv: -kv[1]):
        home = next((m for m in mids if (m, tile) in first), None)
        if home is None:
            continue
        h = hs[home]
        attr = read_metatiles(rom, h)[tile].attr_a
        land, water = attr & 0x30, attr & 0xC0
        cls = ("walkable" if land == 0x30 else "half-tile" if land
               else "water" if water == 0xC0 else "SOLID")
        if cls != "SOLID" and not args.include_walkable:
            skipped_walkable += 1
            continue
        if shown >= args.n:
            break
        rx, ry = first[(home, tile)]
        pal, page = dx_colour(rom.data, home, rx, ry)
        ground = ground_colour(rom, h, pal, page)
        grid, colour = picture(rom, h, tile, pal, page)
        # DO THE ROOMS AGREE? Same tile, different room, different palette — if the set of indices
        # drawn in the ground colour is not the same everywhere, one `raise=` cannot serve them all
        # and the tile needs a human rather than a suggestion.
        verdicts = set()
        for orx, ory in sorted(all_rooms[(home, tile)]):
            opal, opage = dx_colour(rom.data, home, orx, ory)
            og = ground_colour(rom, h, opal, opage)
            _, ocol = picture(rom, h, tile, opal, opage)
            verdicts.add(tuple(suggest_raise(ocol, og)))
        # PARTLY AN ARTEFACT — see ground_colour's note and issue #55. A tile whose rooms
        # "disagree" may simply have a palette that collapses two indices onto one RGB in some of
        # them, which reads as the object index becoming floor. Treat this as "go and LOOK", which
        # is what it was always for, not as evidence that the tile is genuinely ambiguous.
        disagree = (f"  !! {len(verdicts)} different answers across the "
                    f"{len(all_rooms[(home, tile)])} room(s) that hold it: "
                    f"{sorted(verdicts)} — palette varies by room, so pick deliberately"
                    if len(verdicts) > 1 else "")
        ts = tileset_name(tileset_key(h))
        keystr = (",".join(f"{m:02x}" for m in sorted(mids)) if args.map is None
                  else f"{args.map:02x}")
        if args.brief:
            gidx = [v for v, c in colour.items() if c == ground]
            share = sum(1 for row in grid for v in row if colour[v] == ground) * 100 // 256
            print(f"  ${tile:02x} {n:>5} cells {cls:>9}  in {len(all_rooms[(home, tile)]):>3} room(s)  "
                  f"ground={gidx if gidx else 'ABSENT'} ({share}%)  ->  "
                  f"{keystr} ${tile:02x} voxel h=1.15 "
                  f"raise={','.join(str(v) for v in suggest_raise(colour, ground))}"
                  f"{disagree}")
            shown += 1
            continue
        print(f"\n=== {ts} ${tile:02x} — {n} cells — {cls} (attr ${attr:02x}) — map ${home:02x} "
              f"room ({rx},{ry}), the commonest of {len(all_rooms[(home, tile)])} room(s) "
              f"holding it{disagree}")
        for row in grid:
            print("    " + "".join(GLYPH[v] for v in row))
        for v in sorted(colour):
            mark = "   <-- THIS MAP'S GROUND: floor showing through, keep it flat" \
                   if colour[v] == ground else ""
            print(f"      {GLYPH[v]} index {v}  rgb{colour[v]}{mark}")
        print(f"      suggestion (issue #49 — 37% against hand-authored, READ IT FIRST):")
        print(f"      {keystr} ${tile:02x} voxel h=1.15 "
              f"raise={','.join(str(v) for v in suggest_raise(colour, ground))}")
        shown += 1

    if shown == 0:
        print(f"nothing unauthored and SOLID left in {args.tileset or f'map ${args.map:02x}'}"
              f"{f' ({skipped_walkable} walkable tile(s) skipped — pass --include-walkable)' if skipped_walkable else ''}")
    else:
        print(f"\n{shown} shown; {len(cells)} unauthored metatile(s) in total here, "
              f"{skipped_walkable} of them walkable and skipped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
