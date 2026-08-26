#!/usr/bin/env python3
"""Generate map-$00 terrain from FFA's connected cliff contours alone.

The ROM supplies the horizontal terrace components and projected facade depth.  Committed complete
room topologies remain exact overrides because their facade/climb records refer to stable support
names.  Output is a private derived cache under ``data/generated`` and contains no game bytes.
"""
from __future__ import annotations

import argparse
import os
import pathlib
import sys


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
EXTRACT_DIR = pathlib.Path(__file__).resolve().parent / "extract"
sys.path.insert(0, str(EXTRACT_DIR))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from derive_ffa_terrain import decode_connected_grid                                      # noqa: E402
from ffa_contours import derive_contours, load_wall_metatiles, selftest as contour_selftest  # noqa: E402
from ffa_rom import RomError, read_map_headers, read_map_rooms, read_metatiles, resolve_rom  # noqa: E402
from generate_world_terrain import exact_topology_rooms                                  # noqa: E402
from terrain_topology import (VOXELS_PER_CELL, exclude_rooms, format_supports, pack_supports,  # noqa: E402
                              parse_seed_supports, rectangle_cells, subtract_occupied)


def contour_voxels(result) -> dict[int, set[tuple[int, int]]]:
    occupied: dict[int, set[tuple[int, int]]] = {}
    for component_id, component in enumerate(result.components):
        if component_id == result.base_component:
            continue
        level_quarters = result.levels[component_id] * VOXELS_PER_CELL
        cells = occupied.setdefault(level_quarters, set())
        for x, z in component:
            for vz in range(z * VOXELS_PER_CELL, (z + 1) * VOXELS_PER_CELL):
                for vx in range(x * VOXELS_PER_CELL, (x + 1) * VOXELS_PER_CELL):
                    cells.add((vx, vz))
    return occupied


def write_generated(output: pathlib.Path, seed_lines: list[str], supports: list[str]) -> None:
    lines = [
        "# GENERATED PRIVATE CACHE — do not commit.",
        "# Source: FFA map-$00 connected cliff/vine contours; no AoM data is used.",
        "# Each projected facade row contributes one relative terrain level.",
        "# Complete committed room topologies and their stable support names remain exact overrides.",
        "",
        *seed_lines,
        "",
        *supports,
        "",
    ]
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(output.suffix + ".new")
    temporary.write_text("\n".join(lines), encoding="utf-8")
    os.replace(temporary, output)


def generate(rom, source: pathlib.Path, map_index: int, class_def: pathlib.Path,
             seed: pathlib.Path, output: pathlib.Path) -> None:
    header = read_map_headers(rom)[map_index]
    rooms = read_map_rooms(rom, header)
    grid = decode_connected_grid(rom, header, rooms)
    wall_metatiles = load_wall_metatiles(class_def)
    vine_metatiles = {
        index for index, metatile in enumerate(read_metatiles(rom, header))
        if (metatile.attr_a | metatile.attr_b << 8) & 0x0800
    }
    result = derive_contours(grid, wall_metatiles | vine_metatiles)
    derived = contour_voxels(result)

    authored_rooms = exact_topology_rooms(seed.parent, map_index)
    derived, authored_voxels = exclude_rooms(derived, authored_rooms)
    seed_lines, seed_cells = parse_seed_supports(seed)
    generated = subtract_occupied(derived, seed_cells)
    supports = pack_supports(generated)
    if rectangle_cells(supports) != generated:
        raise RuntimeError("support packing changed the FFA-derived occupied voxel set")
    if not generated or not supports or result.wall_cells == 0:
        raise RuntimeError("FFA contour derivation exercised no facade-backed elevated terrain")
    write_generated(output, seed_lines, format_supports(supports))

    raw_voxels = sum(len(cells) for cells in contour_voxels(result).values())
    derived_voxels = sum(len(cells) for cells in derived.values())
    generated_voxels = sum(len(cells) for cells in generated.values())
    levels = ",".join(f"{level / VOXELS_PER_CELL:g}" for level in sorted(derived))
    print(f"FFA map ${map_index:02x}: {rooms.width}x{rooms.height} rooms, "
          f"{len(grid[0])}x{len(grid)} = {len(grid[0]) * len(grid)} metatile cells decoded from {source}")
    tight_edges = sum(result.levels[high] == result.levels[low] + depth
                      for high, low, depth in result.edges)
    print(f"contours: {result.wall_cells} facade cells, {len(result.components)} horizontal components, "
          f"{len(result.edges)} descent candidates ({tight_edges} shortest-path edges), "
          f"{len(result.levels)}/{len(result.components)} reached")
    print(f"relative levels [{levels}]: {raw_voxels} elevated quarter-cell voxels; "
          f"{authored_voxels} replaced by {len(authored_rooms)} exact committed rooms, "
          f"{derived_voxels} retained")
    print(f"topology: {generated_voxels} generated voxels after {len(seed_lines)} stable seed supports, "
          f"packed losslessly into {len(supports)} support polygons")
    print(f"wrote {output}; AoM inputs read: 0")


def selftest() -> None:
    contour_selftest()
    class Result:
        components = (frozenset({(0, 0)}), frozenset({(2, 3), (3, 3)}))
        levels = (0, 5)
        base_component = 0

    occupied = contour_voxels(Result())
    assert set(occupied) == {20} and len(occupied[20]) == 32
    assert min(occupied[20]) == (8, 12) and max(occupied[20]) == (15, 15)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src/world/outdoor_metatile_classes.def")
    parser.add_argument("--seed", type=pathlib.Path,
                        default=PROJECT_ROOT / "data/diorama/terrain/00-map.terrain")
    parser.add_argument("--output", type=pathlib.Path,
                        default=PROJECT_ROOT / "data/generated/terrain/00-map.terrain")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: nested contour depths survived component-to-quarter-cell conversion "
              "with exact level and extents (4/4 checks passed)")
        return 0
    try:
        rom, source, note = resolve_rom(args.rom)
        generate(rom, source, args.map, args.class_def, args.seed, args.output)
    except (FileNotFoundError, IndexError, OSError, RomError, RuntimeError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2
    if note:
        print(f"WARNING: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
