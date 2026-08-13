#!/usr/bin/env python3
"""Weave a MagicaVoxel .vox model from a plain-text plan.

    tools/vox/weave.py data/diorama/voxels/src/stool.vxt

writes `stool.vox` beside the `voxels/` directory the game reads.

WHY A TEXT PLAN AND NOT JUST MAGICAVOXEL. Both, actually: the game reads .vox, so a model can be
opened and dragged around in MagicaVoxel like any other. But a plan that is text can be reviewed in
a diff, edited over ssh, and — the point here — WRITTEN, one layer at a time, by someone weaving a
16-voxel object out of four Game Boy shades. A binary blob in the repo is a thing nobody can read;
its plan is a thing anyone can.

TWO FORMATS, and the first one is the one to reach for.

A HEIGHTS grid: one character per pixel of the game's own tile, saying how tall that pixel stands.
This is what "convert the game's object into voxels" actually is — the picture is already there, and
the only thing missing is the third dimension, which is the only thing a human has to supply. Place
it with paint=tile (the default) and every column is coloured by the very pixel it grew out of.

    heights                 # 0-9 a-f = column height in voxels, '.' = nothing there
      ................
      ....4444....
      ...

For a model taller than 15 voxels, use whitespace-separated decimal heights instead. The two forms
are deliberately separate: `f` remains an existing compact-plan height of 15, never an ambiguous
prefix of a larger number.

    heights decimal
      0 0 0 16 16 16 16 0 0
      0 0 0 32 32 32 32 0 0

LAYERS, for a shape a heightmap cannot express — anything that overhangs, like a table top wider
than its legs. Layers run from the ground up; within a layer, the first row is the BACK of the
object (furthest from the camera), so a layer reads like the top-down view the game itself draws.

    # a stool, in the four shades of map $03
    palette
      . = none              # '.' is always empty; naming it is optional
      l = 5f6557            # rrggbb
      t = a7b299
      h = 171915
    layer 0                 # the floor level
      .l..l.
      ......
      .l..l.
    layer 1
      ...

Every layer must have the same number of rows and the same row width, or the file is rejected:
a ragged plan means a miscounted row, and padding it silently would put voxels where nobody put
them. A character with no palette entry is an error naming the character and the line it is on.
"""
import argparse
import os
import re
import struct
import sys


class PlanError(Exception):
    pass


HEIGHT_CHARS = "0123456789abcdef"
MAX_VOXEL_AXIS = 256  # XYZI stores each coordinate in one byte: 0..255.


def parse_plan(text, source="<plan>"):
    """-> (palette, layers, game_colours). A heights grid is expanded into layers here, so
    everything downstream sees one representation."""
    palette = {}
    game_colours = {}      # char -> game colour index 0..3
    layers = []
    heights = []           # rows of ints, when the plan is a heightmap
    current = None
    mode = None
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        stripped = line.strip()
        if stripped == "palette":
            mode = "palette"
            continue
        if stripped == "heights":
            if layers:
                raise PlanError(f"{source}:{lineno}: a plan is either a heights grid or layers, "
                                f"not both — they say the same thing two ways and would disagree")
            mode = "heights"
            continue
        if stripped == "heights decimal":
            if layers:
                raise PlanError(f"{source}:{lineno}: a plan is either a heights grid or layers, "
                                f"not both — they say the same thing two ways and would disagree")
            mode = "heights-decimal"
            continue
        m = re.fullmatch(r"layer\s+(\d+)", stripped)
        if m:
            index = int(m.group(1))
            if index != len(layers):
                raise PlanError(
                    f"{source}:{lineno}: 'layer {index}' but the previous layer was "
                    f"{len(layers) - 1 if layers else 'none'} — layers must be consecutive "
                    f"from 0, so a missed one cannot silently shift the model down")
            current = []
            layers.append(current)
            mode = "layer"
            continue
        if mode == "palette":
            m = re.fullmatch(r"(\S)\s*=\s*(\S+)", stripped)
            if not m:
                raise PlanError(f"{source}:{lineno}: palette lines look like 'a = rrggbb'")
            char, value = m.group(1), m.group(2).lower().lstrip("#")
            if value == "none":
                continue
            # g0..g3 mean "the game's colour index N in whatever palette this cell is drawn with",
            # resolved live by the renderer when the placement says palette=game. They still need an
            # RGB in the file, because MagicaVoxel has nowhere else to put one — so they get a grey
            # ramp, which is what the model looks like in the editor and never what it looks like in
            # the game. The MAPPING is the palette slot: g0..g3 must land in entries 1..4.
            if re.fullmatch(r"g[0-3]", value):
                game_colours[char] = int(value[1])
                continue
            if not re.fullmatch(r"[0-9a-f]{6}", value):
                raise PlanError(f"{source}:{lineno}: '{value}' is not rrggbb")
            palette[char] = (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16))
            continue
        if mode == "heights" or mode == "heights-decimal":
            # Existing plans use one hexadecimal digit per footprint pixel. Numeric rows are the
            # extension for a taller model: whitespace keeps `f` unambiguously at 15.
            fields = stripped.split()
            if mode == "heights":
                row = fields[0]
                for ch in row:
                    if ch != "." and ch not in HEIGHT_CHARS:
                        raise PlanError(
                            f"{source}:{lineno}: '{ch}' is not a compact height — want 0-9 or a-f "
                            "(0 to 15), or whitespace-separated decimal heights up to 256")
                heights.append([0 if c == "." else HEIGHT_CHARS.index(c) for c in row])
            else:
                numeric = []
                for token in fields:
                    if token == ".":
                        numeric.append(0)
                        continue
                    if not token.isdecimal():
                        raise PlanError(
                            f"{source}:{lineno}: '{token}' is not a decimal height — want 0..256 "
                            "or '.' for nothing")
                    value = int(token)
                    if value > MAX_VOXEL_AXIS:
                        raise PlanError(
                            f"{source}:{lineno}: height {value} exceeds {MAX_VOXEL_AXIS} voxels; "
                            "the .vox XYZI coordinate is one byte")
                    numeric.append(value)
                heights.append(numeric)
            continue
        if mode == "layer":
            current.append(line.strip("\n").lstrip())
            continue
        raise PlanError(f"{source}:{lineno}: expected 'palette' or 'layer <n>' first")

    if heights:
        # One grid becomes N layers, N being the tallest column. Expanded here rather than handled
        # separately downstream, so a heightmap and a layered plan cannot drift apart in behaviour.
        width = max(len(r) for r in heights)
        for y, row in enumerate(heights):
            if len(row) != width:
                raise PlanError(
                    f"{source}: heights row {y} is {len(row)} wide and row 0 is {width}. Pad it "
                    f"with '.' so what is empty is written down")
        tallest = max((max(r) if r else 0) for r in heights)
        if tallest == 0:
            raise PlanError(f"{source}: every column in the heights grid is 0 — nothing to weave")
        # 'h' is a stand-in colour. A heightmap plan is coloured by the game's own tile
        # (paint=tile), so the file's palette is never what the game draws; it exists because the
        # format demands one and because MagicaVoxel has to show something.
        palette.setdefault("h", (0x9E, 0x9E, 0x9E))
        for z in range(tallest):
            layers.append(["".join("h" if h > z else "." for h in row) for row in heights])

    if not layers:
        raise PlanError(f"{source}: no layers and no heights grid — there is nothing to weave")
    rows = len(layers[0])
    width = max(len(r) for r in layers[0])
    for z, layer in enumerate(layers):
        if len(layer) != rows:
            raise PlanError(
                f"{source}: layer {z} has {len(layer)} row(s), layer 0 has {rows}. Every layer "
                f"must be the same shape — a short layer is a miscount, not a shorthand")
        for y, row in enumerate(layer):
            if len(row) != width:
                raise PlanError(
                    f"{source}: layer {z} row {y} is {len(row)} wide, layer 0 is {width}. Pad it "
                    f"with '.' so what is empty is written down")
    if width > MAX_VOXEL_AXIS or rows > MAX_VOXEL_AXIS or len(layers) > MAX_VOXEL_AXIS:
        raise PlanError(
            f"{source}: model is {width}x{rows}x{len(layers)}, but .vox XYZI coordinates permit "
            f"at most {MAX_VOXEL_AXIS} along each axis")
    return palette, layers, game_colours


def plan_to_voxels(palette, layers, game_colours, source="<plan>"):
    """-> (size, voxels, colours) in MagicaVoxel's axes: x right, y away, z up."""
    rows = len(layers[0])
    width = len(layers[0][0])
    colours = []              # index i of this list is palette index i+1
    index_of = {}
    voxels = []
    # A plan that uses the game's colours pins entries 1..4 to indices 0..3, in that order and
    # whether or not every one of them is used: the renderer reads the slot, so a gap would shift
    # every colour after it. The grey ramp is only what MagicaVoxel shows.
    GAME_RAMP = [(0xEF, 0xFF, 0xDB), (0xA7, 0xB2, 0x99), (0x5F, 0x65, 0x57), (0x17, 0x19, 0x15)]
    if game_colours:
        colours.extend(GAME_RAMP)
    for z, layer in enumerate(layers):
        for r, row in enumerate(layer):
            for x, char in enumerate(row):
                if char == ".":
                    continue
                if char in game_colours:
                    voxels.append((x, rows - 1 - r, z, game_colours[char] + 1))
                    continue
                if char not in palette:
                    raise PlanError(
                        f"{source}: layer {z} row {r} uses '{char}', which the palette does not "
                        f"define. Known: "
                        f"{' '.join(sorted(set(palette) | set(game_colours))) or '(none)'}")
                rgb = palette[char]
                if rgb not in index_of:
                    if len(colours) >= 255:
                        raise PlanError(f"{source}: more than 255 distinct colours")
                    colours.append(rgb)
                    index_of[rgb] = len(colours)   # 1-based, as the format wants
                # The plan's FIRST row is the back of the object. MagicaVoxel's y grows away from
                # the default view, so the first row is the largest y.
                voxels.append((x, rows - 1 - r, z, index_of[rgb]))
    if not voxels:
        raise PlanError(f"{source}: every cell is empty — the model has no voxels")
    return (width, rows, len(layers)), voxels, colours


def vox_bytes(size, voxels, colours):
    """Encode one plan deterministically so checked-in models can be verified, not just rewritten."""
    def chunk(cid, content, children=b""):
        return cid + struct.pack("<ii", len(content), len(children)) + content + children

    body = b""
    body += chunk(b"SIZE", struct.pack("<iii", *size))
    xyzi = struct.pack("<i", len(voxels))
    for x, y, z, c in voxels:
        xyzi += bytes((x, y, z, c))
    body += chunk(b"XYZI", xyzi)
    rgba = b""
    for i in range(256):
        if i < len(colours):
            r, g, b = colours[i]
            rgba += bytes((r, g, b, 255))
        else:
            rgba += bytes((0, 0, 0, 255))
    body += chunk(b"RGBA", rgba)

    return b"VOX " + struct.pack("<i", 150) + chunk(b"MAIN", b"", body)


def write_vox(path, size, voxels, colours):
    with open(path, "wb") as f:
        f.write(vox_bytes(size, voxels, colours))


def selftest():
    """Prove both height syntaxes and the coordinate limit can produce their opposite answer."""
    failures = 0

    def check(condition, message):
        nonlocal failures
        if condition:
            print(f"selftest: OK — {message}")
        else:
            print(f"selftest: FAIL — {message}", file=sys.stderr)
            failures += 1

    palette, layers, _ = parse_plan("heights\n  .f.\n", "<legacy>")
    size, voxels, _ = plan_to_voxels(palette, layers, {}, "<legacy>")
    check(size == (3, 1, 15) and len(voxels) == 15,
          "legacy compact f remains a 15-voxel column")

    palette, layers, _ = parse_plan("heights decimal\n  . 16 256 .\n", "<numeric>")
    size, voxels, _ = plan_to_voxels(palette, layers, {}, "<numeric>")
    check(size == (4, 1, 256) and len(voxels) == 272 and max(v[2] for v in voxels) == 255,
          "numeric heights produce columns above 15 and reach coordinate 255")

    try:
        parse_plan("heights decimal\n  257\n", "<too-tall>")
    except PlanError:
        check(True, "height 257 is refused instead of overflowing the XYZI byte")
    else:
        check(False, "height 257 is refused instead of overflowing the XYZI byte")

    try:
        parse_plan("heights decimal\n  1 1\n 1\n", "<ragged>")
    except PlanError:
        check(True, "numeric rows with different widths are refused")
    else:
        check(False, "numeric rows with different widths are refused")

    encoded = vox_bytes((1, 1, 1), [(0, 0, 0, 1)], [(1, 2, 3)])
    check(encoded == vox_bytes((1, 1, 1), [(0, 0, 0, 1)], [(1, 2, 3)])
          and encoded != vox_bytes((1, 1, 1), [(0, 0, 0, 1)], [(3, 2, 1)]),
          "model encoding is deterministic and detects a changed palette")
    return 1 if failures else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("plan", nargs="*", help="one or more .vxt plans")
    ap.add_argument("-o", "--out-dir", default=None,
                    help="where the .vox files go (default: the plan's parent's parent, i.e. "
                        "src/foo.vxt -> ../foo.vox)")
    ap.add_argument("--check", action="store_true",
                    help="verify each existing .vox is exactly what its .vxt plan weaves; do not write")
    ap.add_argument("--selftest", action="store_true",
                    help="exercise legacy and numeric height grids, including the XYZI limit")
    args = ap.parse_args()

    if args.selftest:
        return selftest()
    if not args.plan:
        ap.error("provide at least one .vxt plan, or run --selftest")

    failures = 0
    for plan_path in args.plan:
        if not os.path.isfile(plan_path):
            print(f"error: no such plan: {plan_path}", file=sys.stderr)
            failures += 1
            continue
        name = os.path.splitext(os.path.basename(plan_path))[0]
        out_dir = args.out_dir or os.path.dirname(os.path.dirname(os.path.abspath(plan_path)))
        out_path = os.path.join(out_dir, name + ".vox")
        try:
            with open(plan_path) as f:
                palette, layers, game_colours = parse_plan(f.read(), plan_path)
            size, voxels, colours = plan_to_voxels(palette, layers, game_colours, plan_path)
        except PlanError as e:
            print(f"error: {e}", file=sys.stderr)
            failures += 1
            continue
        encoded = vox_bytes(size, voxels, colours)
        if args.check:
            try:
                with open(out_path, "rb") as f:
                    existing = f.read()
            except OSError as e:
                print(f"error: {out_path}: cannot verify model: {e}", file=sys.stderr)
                failures += 1
                continue
            if existing != encoded:
                print(f"error: {out_path}: does not match {plan_path}; run "
                      f"tools/vox/weave.py {plan_path}", file=sys.stderr)
                failures += 1
                continue
        else:
            write_vox(out_path, size, voxels, colours)
        how = "the game's own palette" if game_colours else "its own colours"
        verb = "matches" if args.check else "->"
        print(f"{plan_path} {verb} {out_path}: {size[0]}x{size[1]}x{size[2]}, "
              f"{len(voxels)} voxel(s), {len(colours)} colour(s), drawn in {how}")

    # A run that wrote nothing must not look like a run that wrote everything.
    if failures:
        print(f"{failures} plan(s) failed", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
