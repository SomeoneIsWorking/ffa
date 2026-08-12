#!/usr/bin/env python3
"""Find `raise=` subsets that will render as a COMB rather than as an object.

    tools/extract/comb_check.py                 # every voxel placement with a raise= subset
    tools/extract/comb_check.py --map 08
    tools/extract/comb_check.py --selftest

WHY THIS EXISTS. `raise=1,2,3` in shapes.txt is a CLAIM: that the metatile's four colour indices
split into an OBJECT (raised) and the FLOOR it stands on (left flat). That is true of a tree drawn
on plain grass. It is false of anything SHADED — on a craggy cliff face the lightest index is the
sunlit top of each crag, scattered right across the tile, so leaving it flat punches DAYLIGHT
through the middle of the object. Issue #50 found several of those by rendering rooms one at a
time and looking.

Rendering every room is not a plan, and part of that difference IS a property of the mask rather
than of the render: an object on a floor is a coherent blob, and shading is speckle or holes. So:

    components   4-connected components of the raised mask
    loners       raised pixels with no raised 4-neighbour — a single standing column
    holes        unraised pixels fully surrounded by raised ones — daylight through the object

Measured: outdoor `$47`, a tree, is 1 component and 0 holes. Outdoor `$41` and `$31`, cliff faces,
are also 1 component — but 35 and 58 HOLES. Indoor `$16`, a flame, is 8 components with 4 loners.
The three counters do not agree with each other, which is why all three are printed.

WHAT IT CANNOT SEE, and this is the whole point of printing the denominator:

  * It says nothing about whether the tile is the right SHAPE, only whether the mask is coherent.
    A perfectly connected mask on a tile that should be a woven model still scores 0 here. This is
    not hypothetical: outdoor `$7f`, 157 cells of CONIFER, sat at OK as a 1.15-cell prism until it
    was found by ranking on cells rather than on score. Run with `--by-cells` and read the whole
    top of the list, whatever its verdict says.
  * TWO CONFIRMED FALSE-POSITIVE CLASSES, both checked by rendering rather than argued:
      - DOOR JAMBS. Indoor `$03`/`$14` and `$20`/`$25`/`$30`/`$35` score COMB. They are half wall
        and half floor with an opening between, and the "fragments" the score counts ARE the
        doorway. Rendered on map $06 (7,7) and map $03 (2,2): correct as authored.
      - FENCES AND RAILINGS. Indoor `$2a`, 256 cells and the largest subset left, scores SUSPECT
        on 19 holes. It is a railing of posts and the holes are the gaps BETWEEN the posts.
        Rendered on map $04 (5,2): correct as authored.
    The common shape: where the game draws an object that genuinely has daylight through it, the
    score cannot tell that from daylight punched through one that should not.
  * It cannot see `raise=0,1,2,3` (a solid block) or `flat` or `model`, because those make no
    object/floor claim at all. Those counts are printed so a small worklist is not mistaken for
    a clean file.
  * A metatile's palette belongs to the ROOM (claims C036-C038), but the MASK does not — it is
    the colour INDEX per pixel, which is the same in every room. So unlike tile_look this does
    not need to pick a room, and cannot be wrong about which one.
  * It ranks by mask incoherence, not by cells of the world. A hideous tile used twice outranks
    a mildly speckled one used 900 times. Cell counts are printed alongside; read both.

WHAT IT SCORED WHEN RUN AGAINST BOTH CLASSES, which is the only reason to trust any of it. Six
tiles already proved bad by rendering them, and five believed fine:

    $41 outdoor cliff   SUSPECT  cmp=1  hole=35   correct — the holes ARE the comb
    $31 outdoor cliff   SUSPECT  cmp=1  hole=58   correct
    $47 outdoor tree    OK       cmp=1  hole=0    MISSED
    $4f cave spire      OK       cmp=1  hole=0    MISSED
    $37 indoor cone     OK       cmp=1  hole=0    MISSED
    $3b outdoor rock    OK       cmp=2  hole=0    MISSED
    $16 indoor flame    COMB     cmp=8  lone=4    correct, and I had it labelled fine
    $20 $25 wall edge   COMB     cmp=8  lone=4    a WEST DOORWAY; the notch is the opening
    $44 cave plants     OK                        correct
    $0d indoor stool    SUSPECT  cmp=7  lone=3    at h=0.38 the fragments are texture, not comb

Four misses out of six. THE HYPOTHESIS WAS INCOMPLETE: there are TWO defects, and this measures
one. A fragmented mask (cliffs, the flame) genuinely combs. But $47, $4f, $37 and $3b had SOLID
masks — one component, no holes — and still looked wrong, because the defect there is different:
a solid prism 1.15 cells tall whose vertical sides are `paint=tile` smearing the top pixel
downwards, so a tree is a striped stump. Measured directly: re-authoring $47 back to
`voxel h=1.15 raise=1,2,3` and rendering map $00 (15,13) shows a solid canopy on a streaked
skirt, not a bundle of stalks (scratch/screenshots/weave/ab-47-old-crop.png).

So: a COMB here is worth looking at, and an OK here is NOT a clean bill of health. This tool
cannot see height, and height is half the problem. Two of the five tiles I called "renders fine"
were wrong — the labels, not the tool — which is its own lesson about scoring a discriminator
against beliefs instead of against renders.
"""
import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ffa_rom import (RomError, decode_tile, read_map_headers,  # noqa: E402
                     read_metatiles, resolve_rom)
from world_census import census_map, tileset_key, tileset_name  # noqa: E402

SHAPES = "data/diorama/shapes.txt"


def mask_of(rom, header, tile, raised):
    """The 16x16 boolean mask of pixels that would STAND UP under this raise= set."""
    mt = read_metatiles(rom, header)
    if tile >= len(mt):
        return None
    grid = [[False] * 16 for _ in range(16)]
    for quad, ti in enumerate(mt[tile].tiles):
        px = decode_tile(rom, header.gfx_bank, header.gfx_addr + ti * 16)
        for y in range(8):
            for x in range(8):
                grid[(quad // 2) * 8 + y][(quad % 2) * 8 + x] = px[y * 8 + x] in raised
    return grid


def score(mask):
    """(components, loners, holes) — the three ways a mask says 'speckle' instead of 'object'."""
    seen = [[False] * 16 for _ in range(16)]
    comps = 0
    for sy in range(16):
        for sx in range(16):
            if not mask[sy][sx] or seen[sy][sx]:
                continue
            comps += 1
            stack = [(sy, sx)]
            seen[sy][sx] = True
            while stack:
                y, x = stack.pop()
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < 16 and 0 <= nx < 16 and mask[ny][nx] and not seen[ny][nx]:
                        seen[ny][nx] = True
                        stack.append((ny, nx))
    loners = 0
    for y in range(16):
        for x in range(16):
            if not mask[y][x]:
                continue
            if not any(0 <= y + dy < 16 and 0 <= x + dx < 16 and mask[y + dy][x + dx]
                       for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                loners += 1
    # A hole is unraised and cannot reach the tile edge without crossing raised pixels.
    outside = [[False] * 16 for _ in range(16)]
    stack = [(y, x) for y in range(16) for x in (0, 15) if not mask[y][x]]
    stack += [(y, x) for x in range(16) for y in (0, 15) if not mask[y][x]]
    for y, x in stack:
        outside[y][x] = True
    while stack:
        y, x = stack.pop()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < 16 and 0 <= nx < 16 and not mask[ny][nx] and not outside[ny][nx]:
                outside[ny][nx] = True
                stack.append((ny, nx))
    holes = sum(1 for y in range(16) for x in range(16) if not mask[y][x] and not outside[y][x])
    return comps, loners, holes


def verdict(comps, loners, holes):
    """COMB / SUSPECT / OK. A triage order, not a proof — every COMB still has to be looked at,
    and an OK is not a clean bill of health. Scored against both classes on real renders it caught
    2 of 6 known-bad tiles and flagged 3 of 5 I had believed fine, of which 1 really was bad and I
    was wrong; see the measured table in the module docstring before trusting any single row."""
    if comps >= 8 or loners >= 6:
        return "COMB"
    if comps >= 4 or holes >= 8:
        return "SUSPECT"
    return "OK"


def placements(path):
    """Every shapes.txt line, as (maps, tile, shape, raise_set_or_None). Lines it cannot parse are
    RETURNED as failures rather than skipped: a parser that quietly drops what it cannot read is
    how a partial sweep gets reported as a complete one (issue #48)."""
    out, bad = [], []
    p = pathlib.Path(path)
    if not p.is_file():
        return None, [f"no such file: {path}"]
    for n, line in enumerate(p.read_text().splitlines(), 1):
        body = line.split("#", 1)[0].split()
        if not body:
            continue
        if len(body) < 3:
            bad.append(f"line {n}: only {len(body)} field(s)")
            continue
        try:
            maps = ([-1] if body[0] == "*"
                    else [int(tok.lstrip("$"), 16) for tok in body[0].split(",")])
            tile = int(body[1].lstrip("$"), 16)
        except ValueError:
            bad.append(f"line {n}: cannot read map/tile from {body[0]!r} {body[1]!r}")
            continue
        raised = None
        for kv in body[3:]:
            if kv.startswith("raise="):
                try:
                    raised = {int(t) for t in kv[6:].split(",")}
                except ValueError:
                    bad.append(f"line {n}: cannot read {kv!r}")
        out.append((maps, tile, body[2], raised, n))
    return out, bad


def selftest() -> int:
    fails = []

    def grid(rows):
        return [[c == "#" for c in r.ljust(16, ".")] for r in (rows + ["."] * 16)[:16]]

    # A solid blob: one object on a floor. This is the class that must NOT be flagged.
    blob = grid(["." * 16] * 4 + ["...##########..."] * 8 + ["." * 16] * 4)
    c, l, h = score(blob)
    if (c, l, h) != (1, 0, 0):
        fails.append(f"solid blob scored {(c, l, h)}, expected (1, 0, 0)")
    if verdict(c, l, h) != "OK":
        fails.append(f"solid blob verdict {verdict(c, l, h)}, expected OK")

    # Speckle: every other pixel, which is exactly what shading looks like. MUST be flagged.
    speck = [[(x + y) % 2 == 0 for x in range(16)] for y in range(16)]
    c, l, h = score(speck)
    if c < 8:
        fails.append(f"checkerboard found only {c} component(s); it has 128 separate pixels")
    if verdict(c, l, h) != "COMB":
        fails.append(f"checkerboard verdict {verdict(c, l, h)}, expected COMB")

    # A ring: connected, but with daylight through the middle — the cliff-with-a-hole case.
    ring = grid(["..######........"] + ["..#....#........"] * 6 + ["..######........"])
    c, l, h = score(ring)
    if c != 1:
        fails.append(f"ring is one component, scored {c}")
    if h != 6 * 4:
        fails.append(f"ring encloses {6 * 4} cells, scored {h} hole(s)")

    # An empty mask must not claim to be a clean object.
    c, l, h = score([[False] * 16 for _ in range(16)])
    if (c, l, h) != (0, 0, 0):
        fails.append(f"empty mask scored {(c, l, h)}")

    # Two loners and nothing else: the pure isolated-column case.
    two = grid(["#...............", "................", "..............#."])
    c, l, h = score(two)
    if (c, l) != (2, 2):
        fails.append(f"two isolated pixels scored components={c} loners={l}, expected 2 and 2")

    # placements() must REPORT a line it cannot read, not drop it.
    import tempfile
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as fh:
        fh.write("00 $01 voxel h=1 raise=1,2,3\n"
                 "zz $02 voxel h=1\n"
                 "00 $03\n"
                 "* $04 flat\n")
        tmp = fh.name
    got, bad = placements(tmp)
    pathlib.Path(tmp).unlink()
    if len(got) != 2:
        fails.append(f"placements read {len(got)} good line(s), expected 2")
    if len(bad) != 2:
        fails.append(f"placements reported {len(bad)} bad line(s), expected 2 — a silently "
                     f"skipped line is how a partial sweep passes for a complete one")
    if got and got[0][3] != {1, 2, 3}:
        fails.append(f"raise= parsed as {got[0][3]}")
    if placements("/nonexistent/shapes.txt")[0] is not None:
        fails.append("a missing shapes.txt must return None, not an empty sweep")

    for f in fails:
        print(f"[selftest] FAIL  {f}")
    print(f"[selftest] {6} group(s) run, {len(fails)} failed")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom", help="image to read; DEFAULTS TO THE DX IMAGE. DX is the target.")
    ap.add_argument("--shapes", default=SHAPES)
    ap.add_argument("--map", help="one map only, hex")
    ap.add_argument("--all", action="store_true", help="list OK rows too")
    ap.add_argument("--by-cells", action="store_true",
                    help="rank by CELLS OF THE WORLD instead of by score. Use this. Ranking by "
                         "score buried outdoor $7f — 157 cells of conifer still extruded as a "
                         "1.15 prism — at OK, because its mask is solid and this tool cannot see "
                         "the prism defect at all")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()

    try:
        rom, path, note = resolve_rom(args.rom)
    except RomError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    print(f"== COMB CHECK  ({path.name}{'; ' + note if note else ''})")

    plc, bad = placements(args.shapes)
    if plc is None:
        print(f"error: {bad[0]}. CHECKED NOTHING.", file=sys.stderr)
        return 2
    for b in bad:
        print(f"  unreadable: {b}")

    headers = {h.index: h for h in read_map_headers(rom)}
    only = int(args.map, 16) if args.map else None

    cells = {}
    for m, h in headers.items():
        if only is not None and m != only:
            continue
        for t, n in census_map(rom, h).counts.items():
            cells[(m, t)] = cells.get((m, t), 0) + n

    rows, subsets, solids, others, unresolved = [], 0, 0, 0, []
    for maps, tile, shape, raised, line in plc:
        if shape != "voxel":
            others += 1
            continue
        if raised is None or raised == {0, 1, 2, 3}:
            solids += 1
            continue
        subsets += 1
        for m in maps:
            if m == -1:
                continue
            if only is not None and m != only:
                continue
            h = headers.get(m)
            if h is None:
                unresolved.append(f"line {line}: no map ${m:02x}")
                continue
            mask = mask_of(rom, h, tile, raised)
            if mask is None:
                unresolved.append(f"line {line}: map ${m:02x} has no metatile ${tile:02x}")
                continue
            c, l, hl = score(mask)
            # Cells across every map the line names, not just this one: one shapes.txt line is one
            # decision and its cost is the whole tileset's cells, not the first map's share.
            span = sum(cells.get((mm, tile), 0) for mm in maps if mm != -1)
            rows.append((verdict(c, l, hl), c, l, hl, m, tile, span, line))

    order = {"COMB": 0, "SUSPECT": 1, "OK": 2}
    if args.by_cells:
        rows.sort(key=lambda r: -r[6])
    else:
        rows.sort(key=lambda r: (order[r[0]], -r[1], -r[2]))
    seen = set()
    shown = 0
    print(f"{'':4} {'verdict':8} {'cmp':>4} {'lone':>5} {'hole':>5}  {'map':>4} {'tile':>5} "
          f"{'cells':>7}  tileset      line")
    for v, c, l, hl, m, tile, n, line in rows:
        if v == "OK" and not args.all:
            continue
        key = (v, c, l, hl, tile, n)
        if key in seen:          # the same tile on every map of a tileset is one decision
            continue
        seen.add(key)
        shown += 1
        ts = tileset_name(tileset_key(headers[m]))
        print(f"{'':4} {v:8} {c:4} {l:5} {hl:5}  ${m:02x} {'$%02x' % tile:>6} {n:7}  {ts:<11}  {line}")

    combs = sum(1 for r in rows if r[0] == "COMB")
    susp = sum(1 for r in rows if r[0] == "SUSPECT")
    ok = sum(1 for r in rows if r[0] == "OK")
    print(f"\n  {shown} row(s) shown. Of {len(rows)} (map, tile) placement(s) with a raise= "
          f"SUBSET: {combs} COMB, {susp} SUSPECT, {ok} OK.")
    print(f"  shapes.txt holds {subsets} subset line(s), {solids} raise=0,1,2,3 line(s) and "
          f"{others} non-voxel line(s) — the last two make no object/floor claim and CANNOT be "
          f"checked here, so a short list above is not a clean file.")
    for u in unresolved:
        print(f"  unresolved: {u}")
    if not rows:
        print("  NOTHING WAS SCORED. Either no line has a raise= subset, or --map excluded them "
              "all — this is not a pass.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
