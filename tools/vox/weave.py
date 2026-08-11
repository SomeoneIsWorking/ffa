#!/usr/bin/env python3
"""Weave a MagicaVoxel .vox model from a plain-text plan.

    tools/vox/weave.py data/diorama/voxels/src/stool.vxt

writes `stool.vox` beside the `voxels/` directory the game reads.

WHY A TEXT PLAN AND NOT JUST MAGICAVOXEL. Both, actually: the game reads .vox, so a model can be
opened and dragged around in MagicaVoxel like any other. But a plan that is text can be reviewed in
a diff, edited over ssh, and — the point here — WRITTEN, one layer at a time, by someone weaving a
16-voxel object out of four Game Boy shades. A binary blob in the repo is a thing nobody can read;
its plan is a thing anyone can.

THE FORMAT. Layers from the ground up; within a layer, the first row is the BACK of the object
(furthest from the camera), so a layer reads like the top-down view the game itself draws.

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


def parse_plan(text, source="<plan>"):
    """-> (palette {char: (r,g,b)}, layers [ [row_string, ...], ... ])."""
    palette = {}
    game_colours = {}      # char -> game colour index 0..3
    layers = []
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
        if mode == "layer":
            current.append(line.strip("\n").lstrip())
            continue
        raise PlanError(f"{source}:{lineno}: expected 'palette' or 'layer <n>' first")

    if not layers:
        raise PlanError(f"{source}: no layers — there is nothing to weave")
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


def write_vox(path, size, voxels, colours):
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

    with open(path, "wb") as f:
        f.write(b"VOX " + struct.pack("<i", 150))
        f.write(chunk(b"MAIN", b"", body))


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("plan", nargs="+", help="one or more .vxt plans")
    ap.add_argument("-o", "--out-dir", default=None,
                    help="where the .vox files go (default: the plan's parent's parent, i.e. "
                         "src/foo.vxt -> ../foo.vox)")
    args = ap.parse_args()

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
        write_vox(out_path, size, voxels, colours)
        how = "the game's own palette" if game_colours else "its own colours"
        print(f"{plan_path} -> {out_path}: {size[0]}x{size[1]}x{size[2]}, "
              f"{len(voxels)} voxel(s), {len(colours)} colour(s), drawn in {how}")

    # A run that wrote nothing must not look like a run that wrote everything.
    if failures:
        print(f"{failures} plan(s) failed", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
