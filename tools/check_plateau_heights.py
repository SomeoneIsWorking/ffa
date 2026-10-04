#!/usr/bin/env python3
"""Gate: does the authored plateau table still describe FFA map $00?

`data/diorama/terrain/00.plateau-heights` names fourteen metric heights, one per elevated FFA
horizontal component, and its header claims they were calibrated against AoM's M0000 room-state
atlas. That calibration was measured by `tools/measure_aom_height_reference.py`, deleted in
aa75665, so nothing in the tree could re-check it. This tool re-establishes the part that needs no
AoM files, which is the part that catches a tuned height the moment it lands:

  1. every anchor names a decoded FFA horizontal component, never cliff/vine art and never the
     boundary base;
  2. the table names each elevated component exactly once — all 14, no duplicates;
  3. every height is positive, finite, and inside the authored 2..9 cell span.

WHAT IT NEEDS. The FFA ROM, because a horizontal component is a fact about the decoded map. It
never needs the private AoM archive or its `.aomworld` cache: the AoM medians are a separate,
maintainer-only re-measurement. A missing ROM is a refusal, never a pass.

WHY IT RE-DERIVES THE CONTOUR. `world::CliffEmbeddingLibrary::build` (src/world/cliff_embedding.cpp)
owns this rule and is the only place a bad table is rejected at load. This gate reads the same two
`.def` class tables that owner reads and applies the same rule by different code, so agreement is
evidence and divergence is a finding — the arrangement `tools/extract/check_extraction.py` already
uses for the metatile grid. If the two ever disagree, this file is the wrong one.
"""

from __future__ import annotations

import argparse
import collections
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "extract"))

from contact_sheet import room_grid                                     # noqa: E402
from ffa_rom import (RomError, Rom, read_map_headers, read_map_rooms,   # noqa: E402
                     read_metatiles)

PLATEAU_PATH = ROOT / "data/diorama/terrain/00.plateau-heights"
CLASS_DEF = ROOT / "src/world/outdoor_metatile_classes.def"
SLOPE_DEF = ROOT / "src/world/outdoor_slope_metatiles.def"

# The span the file header and docs/re-frontier.md both state. Re-calibration that legitimately
# moves it must move this constant in the same commit, so the gate cannot be widened by accident.
MIN_AUTHORED_HEIGHT = 2.0
MAX_AUTHORED_HEIGHT = 9.0

ROOM_CELLS_W, ROOM_CELLS_H = 10, 8
# terrain_is_cliff_face() in src/world/outdoor_terrain.cpp.
CLIFF_FACE_CLASSES = frozenset({"kVine", "kCliffWall", "kCliffCornerW", "kCliffCornerE"})
# (metatile.attr_a | metatile.attr_b << 8) & 0x0800 is CliffEmbeddingLibrary::build's vine test.
VINE_ATTRIBUTE_BIT = 0x0800


class PlateauError(ValueError):
    """A reason the authored table cannot be the file it claims to be."""


def parse_plateau_heights(text: str, origin: str) -> list[tuple[int, int, float]]:
    """Parse `plateau X Z HEIGHT`, rejecting exactly what world::parse_plateau_height_calibrations
    rejects so the gate and the loader cannot disagree about which file is readable."""
    anchors: list[tuple[int, int, float]] = []
    seen: set[tuple[int, int]] = set()
    for number, raw in enumerate(text.splitlines(), 1):
        body = raw.split("#", 1)[0].split()
        if not body:
            continue
        where = f"{origin}:{number}"
        if len(body) != 4 or body[0] != "plateau":
            raise PlateauError(f"{where}: expected 'plateau X Z HEIGHT'")
        try:
            x, z = int(body[1]), int(body[2])
            height = float(body[3])
        except ValueError as error:
            raise PlateauError(f"{where}: X and Z are integers and HEIGHT is a number") from error
        if x < 0 or z < 0:
            raise PlateauError(f"{where}: anchor ({x},{z}) has a negative coordinate")
        if not height == height or height in (float("inf"), float("-inf")):
            raise PlateauError(f"{where}: height {body[3]!r} is not a finite number")
        if height <= 0.0:
            raise PlateauError(f"{where}: height {height:g} must be positive")
        if not MIN_AUTHORED_HEIGHT <= height <= MAX_AUTHORED_HEIGHT:
            raise PlateauError(
                f"{where}: height {height:g} leaves the authored "
                f"{MIN_AUTHORED_HEIGHT:g}..{MAX_AUTHORED_HEIGHT:g} cell span")
        if (x, z) in seen:
            raise PlateauError(f"{where}: anchor ({x},{z}) is already in the table")
        seen.add((x, z))
        anchors.append((x, z, height))
    if not anchors:
        raise PlateauError(f"{origin}: no plateau records")
    return anchors


def transition_metatiles(metatiles: list, class_def: pathlib.Path, slope_def: pathlib.Path) \
        -> set[int]:
    """The metatiles CliffEmbeddingLibrary::build marks as a transition rather than horizontal art.

    kind 2 is an explicit source slope; kind 1 is a cliff/vine face or a metatile carrying the
    ROM's own vine attribute; everything else is horizontal source art.
    """
    classes = {int(value, 16): terrain for value, terrain in re.findall(
        r"FFA_OUTDOOR_METATILE\((0x[0-9a-fA-F]+),\s*(\w+)\)", class_def.read_text(encoding="utf-8"))}
    slopes = {int(value, 16) for value in re.findall(
        r"FFA_OUTDOOR_SLOPE_METATILE\((0x[0-9a-fA-F]+)\)", slope_def.read_text(encoding="utf-8"))}
    if not classes or not slopes:
        raise PlateauError(f"read no outdoor metatile classes from {class_def} / {slope_def}")
    cliffs = {index for index, terrain in classes.items() if terrain in CLIFF_FACE_CLASSES}
    vine = {index for index, metatile in enumerate(metatiles)
            if (metatile.attr_a | metatile.attr_b << 8) & VINE_ATTRIBUTE_BIT}
    return slopes | cliffs | vine


def label_horizontal_components(grid: list[list[int]], transitions: set[int]) \
        -> tuple[list[list[int]], list[int]]:
    """4-connected flood fill over non-transition cells, matching label_horizontal_components()."""
    height, width = len(grid), len(grid[0])
    if height == 0 or width == 0 or any(len(row) != width for row in grid):
        raise PlateauError("map-$00 grid is empty or ragged")
    labels = [[-1] * width for _ in range(height)]
    sizes: list[int] = []
    for z in range(height):
        for x in range(width):
            if grid[z][x] in transitions or labels[z][x] >= 0:
                continue
            component = len(sizes)
            labels[z][x] = component
            pending = [(x, z)]
            size = 0
            while pending:
                cell_x, cell_z = pending.pop()
                size += 1
                for neighbor_x, neighbor_z in ((cell_x - 1, cell_z), (cell_x + 1, cell_z),
                                                (cell_x, cell_z - 1), (cell_x, cell_z + 1)):
                    if not (0 <= neighbor_x < width and 0 <= neighbor_z < height):
                        continue
                    if grid[neighbor_z][neighbor_x] in transitions or \
                            labels[neighbor_z][neighbor_x] >= 0:
                        continue
                    labels[neighbor_z][neighbor_x] = component
                    pending.append((neighbor_x, neighbor_z))
            sizes.append(size)
    if not sizes:
        raise PlateauError("map $00 decoded no horizontal component")
    return labels, sizes


def boundary_base(sizes: list[int], labels: list[list[int]]) -> int:
    """select_boundary_base(): the largest component touching the map edge. Its height is 0."""
    height, width = len(labels), len(labels[0])
    base, largest = -1, 0
    for component, size in enumerate(sizes):
        if not any(x == 0 or z == 0 or x == width - 1 or z == height - 1
                   for z in range(height) for x in range(width) if labels[z][x] == component):
            continue
        if size > largest:
            base, largest = component, size
    if base < 0:
        raise PlateauError("no horizontal component reaches the map-$00 boundary")
    return base


def check_anchors(anchors: list[tuple[int, int, float]], labels: list[list[int]], sizes: list[int],
                  origin: str) -> None:
    """Every anchor names a distinct elevated horizontal component, and every elevated component
    is named once. Raises on the first failure, the way the loader refuses the whole file."""
    base = boundary_base(sizes, labels)
    elevated = set(range(len(sizes))) - {base}
    named: dict[int, tuple[int, int, float]] = {}
    for x, z, height in anchors:
        if not (0 <= z < len(labels) and 0 <= x < len(labels[0])):
            raise PlateauError(f"{origin}: anchor ({x},{z}) is outside the "
                               f"{len(labels[0])}x{len(labels)} map-$00 cell grid")
        component = labels[z][x]
        if component < 0:
            raise PlateauError(f"{origin}: anchor ({x},{z}) is FFA cliff/vine art, "
                               f"not a horizontal component")
        if component == base:
            raise PlateauError(f"{origin}: anchor ({x},{z}) names the boundary base component, "
                               f"whose height is fixed at 0")
        if component in named:
            other_x, other_z, other_height = named[component]
            raise PlateauError(f"{origin}: anchor ({x},{z}) and ({other_x},{other_z}) both name "
                               f"component {component} (heights {height:g} and {other_height:g})")
        named[component] = (x, z, height)
    if named.keys() != elevated:
        missing = sorted(elevated - named.keys())
        raise PlateauError(f"{origin}: table covers {len(named)}/{len(elevated)} elevated "
                           f"components; first missing component {missing[0]}")


def decode_map_grid(rom: Rom) -> list[list[int]]:
    """Map $00 as one 160x128 metatile grid, decoded room by room through the kept room decoder."""
    header = read_map_headers(rom)[0]
    rooms = read_map_rooms(rom, header)
    if (rooms.width, rooms.height) != (16, 16):
        raise PlateauError(f"map $00 grid is {rooms.width}x{rooms.height}, expected 16x16")
    grid: list[list[int]] = []
    for room_z in range(rooms.height):
        rows: list[list[int]] = [[] for _ in range(ROOM_CELLS_H)]
        for room_x in range(rooms.width):
            tiles = room_grid(rom, header, rooms, room_x, room_z)
            if len(tiles) != ROOM_CELLS_W * ROOM_CELLS_H:
                raise PlateauError(f"room ({room_x},{room_z}) decoded {len(tiles)} metatiles, "
                                   f"expected {ROOM_CELLS_W * ROOM_CELLS_H}")
            for y in range(ROOM_CELLS_H):
                rows[y].extend(tiles[y * ROOM_CELLS_W:(y + 1) * ROOM_CELLS_W])
        grid.extend(rows)
    return grid


def resolve_ffa_rom(explicit: str | None) -> pathlib.Path | None:
    """The ROM this gate needs, in the order the project's own tools use: an explicit path, then
    $FFA_ROM, then the FFA-Disassembly image `love/selftest.lua` reads."""
    if explicit:
        return pathlib.Path(explicit)
    configured = os.environ.get("FFA_ROM", "").strip()
    if configured:
        return pathlib.Path(configured)
    disassembly = ROOT / "third_party/FFA-Disassembly/rom.gb"
    return disassembly if disassembly.is_file() else None


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    accepted = "# header\nplateau 4 3 2\nplateau 5 3 9\n"
    check(parse_plateau_heights(accepted, "fixture") == [(4, 3, 2.0), (5, 3, 9.0)],
          "a two-line table with comments parses")

    rejected = {
        "plateau 1 2\n": "short record",
        "ridge 1 2 3\n": "wrong keyword",
        "plateau 1 2 3 4\n": "trailing field",
        "plateau -1 2 3\n": "negative x",
        "plateau 1 2 0\n": "zero height",
        "plateau 1 2 -3\n": "negative height",
        "plateau 1 2 nan\n": "nan height",
        "plateau 1 2 inf\n": "infinite height",
        "plateau 1 2 1.5\n": "below the authored span",
        "plateau 1 2 9.5\n": "above the authored span",
        "plateau 1 2 3\nplateau 1 2 4\n": "duplicate anchor",
        "plateau 1 2 3\nplateau 1 2\n": "duplicate anchor, short second line",
        "# only comments\n": "no records",
    }
    for text, what in rejected.items():
        try:
            parse_plateau_heights(text, "fixture")
        except PlateauError:
            continue
        raise AssertionError(f"accepted a table with a {what}")

    # A 7x7 synthetic map with two interior two-cell islands walled off by transition art, so the
    # remaining 37 cells form the boundary base. Fencing them off keeps the base unambiguous and
    # gives the fixture two elevated components to name, miss, or double-name.
    grid = [[0] * 7 for _ in range(7)]
    for island_x, island_z in ((2, 2), (2, 5)):
        for fence_x, fence_z in ((island_x - 1, island_z), (island_x + 2, island_z),
                                 (island_x, island_z - 1), (island_x + 1, island_z - 1),
                                 (island_x, island_z + 1), (island_x + 1, island_z + 1)):
            grid[fence_z][fence_x] = 1
    labels, sizes = label_horizontal_components(grid, {1})
    check(len(sizes) == 3 and sorted(sizes) == [2, 2, 33], "the synthetic map labels three components")
    check(boundary_base(sizes, labels) == 0, "the boundary-touching component is the base")
    check_anchors([(2, 2, 2.0), (2, 5, 9.0)], labels, sizes, "fixture")
    for bad, what in (
            ([(1, 2, 2.0)], "transition art"),
            ([(0, 0, 2.0)], "the base component"),
            ([(2, 2, 2.0)], "an unnamed elevated component"),
            ([(7, 0, 2.0)], "an out-of-grid anchor"),
            ([(2, 2, 2.0), (3, 2, 4.0), (2, 5, 9.0)], "two anchors on one component")):
        try:
            check_anchors(bad, labels, sizes, "fixture")
        except PlateauError:
            continue
        raise AssertionError(f"accepted an anchor on {what}")

    print(f"plateau height check selftest: {len(rejected) + 16} cases — grammar, span and duplicate "
          f"fixtures rejected, and every anchor failure (transition art, base, missing component, "
          f"off-grid, doubled) refused")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rom", help="FFA ROM (else $FFA_ROM, else the FFA-Disassembly rom.gb)")
    parser.add_argument("--plateau-heights", type=pathlib.Path, default=PLATEAU_PATH)
    parser.add_argument("--class-def", type=pathlib.Path, default=CLASS_DEF)
    parser.add_argument("--slope-def", type=pathlib.Path, default=SLOPE_DEF)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()

    path = resolve_ffa_rom(args.rom)
    if path is None or not path.is_file():
        print("error: no FFA ROM (checked --rom, $FFA_ROM, third_party/FFA-Disassembly/rom.gb). "
              "A horizontal component is a fact about the decoded map, so this is not a result.",
              file=sys.stderr)
        return 2
    try:
        anchors = parse_plateau_heights(args.plateau_heights.read_text(encoding="utf-8"),
                                        args.plateau_heights.name)
        rom = Rom(path.read_bytes())
        grid = decode_map_grid(rom)
        metatiles = read_metatiles(rom, read_map_headers(rom)[0])
        transitions = transition_metatiles(metatiles, args.class_def, args.slope_def)
        labels, sizes = label_horizontal_components(grid, transitions)
        check_anchors(anchors, labels, sizes, args.plateau_heights.name)
    except (IndexError, KeyError, OSError, RomError, PlateauError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1

    base = boundary_base(sizes, labels)
    heights = [height for _, _, height in anchors]
    classes = collections.Counter(grid[z][x] for z in range(len(grid)) for x in range(len(grid[0]))
                                 if grid[z][x] in transitions)
    print(f"plateau heights: {len(anchors)} anchors over {len(sizes) - 1} elevated map-$00 "
          f"horizontal components; base component {base} stays at 0")
    print(f"  decoded {len(grid[0])}x{len(grid)} cells from {path.name}; "
          f"{len(transitions)} transition metatiles cover {sum(classes.values())} cells")
    print(f"  authored span {min(heights):g}..{max(heights):g} cells, "
          f"{len(set(heights))} distinct heights")
    print("  scope: FFA-side consistency only; the AoM median each height was calibrated against "
          "is re-measured by tools/measure_plateau_heights.py, which needs the private cache")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())