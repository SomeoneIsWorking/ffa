#!/usr/bin/env python3
"""Generate an offline map-$00 height hypothesis from FFA cliff contours.

The ROM supplies the horizontal terrace components and projected facade depth.  Committed complete
room topologies remain exact overrides because their facade/climb records refer to stable support
names. Output is a private diagnostic under ``scratch/raw`` and contains no game bytes. The product
does not load it: source-picture depth was visually falsified as geographic world elevation.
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


def facade_runs(result, grid: list[list[int]], wall_metatiles: set[int]) \
        -> list[tuple[int, int, int, int]]:
    """Return non-overlapping south-facing source strips as x/z0/z1/top-level records.

    Diagonal neighbors are useful for connecting the height graph around corner tiles, but a
    rendered source column belongs to the horizontal cell directly north of it. Restricting visual
    ownership to that direct edge makes every emitted Game Boy cell unique.
    """
    runs = []
    for high, component in enumerate(result.components):
        if high == result.base_component:
            continue
        seeds = {
            (x, z + 1)
            for x, z in component
            if z + 1 < len(grid) and grid[z + 1][x] in wall_metatiles
        }
        for x, start_z in sorted(seeds):
            end_z = start_z
            while end_z < len(grid) and grid[end_z][x] in wall_metatiles:
                end_z += 1
            if end_z >= len(grid):
                continue
            low = result.labels[end_z][x]
            if low < 0 or low == high or result.levels[high] <= result.levels[low]:
                continue
            runs.append((x, start_z, end_z, result.levels[high]))

    owned = set()
    for x, start_z, end_z, _ in runs:
        cells = {(x, z) for z in range(start_z, end_z)}
        overlap = owned & cells
        if overlap:
            raise RuntimeError(f"FFA facade derivation assigned {len(overlap)} source cell(s) twice")
        owned |= cells
    return runs


def format_room_facades(runs: list[tuple[int, int, int, int]], authored_rooms: set[tuple[int, int]]) \
        -> tuple[list[str], int, int]:
    lines = []
    emitted_cells = skipped_cells = 0
    for x, start_z, end_z, high_level in runs:
        plane_z = start_z + high_level
        row = start_z
        while row < end_z:
            room_x = x // 10
            room_y = row // 8
            segment_end = min(end_z, (room_y + 1) * 8)
            rows = segment_end - row
            if (room_x, room_y) in authored_rooms:
                skipped_cells += rows
            else:
                local_x = x - room_x * 10
                local_y = row - room_y * 8
                local_plane_z = plane_z - room_y * 8
                top = plane_z - row
                bottom = plane_z - segment_end
                lines.append(
                    f"room-facade {room_x} {room_y}  {local_x} {local_y} 1 {rows}  "
                    f"{local_x:g} {local_plane_z:g} {local_x + 1:g} {local_plane_z:g} "
                    f"{bottom:g} {top:g} floor=$00"
                )
                emitted_cells += rows
            row = segment_end
    return lines, emitted_cells, skipped_cells


def format_room_levels(result, room_width: int = 10, room_height: int = 8) -> tuple[list[str], int, int]:
    """Carry the connected component result into every room without assigning wall cells a cap.

    A numeric value is the diagnostic horizontal-height hypothesis. A dot is facade art, whose
    standing geometry remains owned by an explicit strip inside this offline representation.
    """
    map_height = len(result.labels)
    map_width = len(result.labels[0]) if map_height else 0
    if not map_width or map_width % room_width or map_height % room_height:
        raise RuntimeError("connected level grid does not divide into complete FFA rooms")
    lines = []
    horizontal_cells = 0
    for room_y in range(map_height // room_height):
        for room_x in range(map_width // room_width):
            for local_y in range(room_height):
                z = room_y * room_height + local_y
                tokens = []
                for local_x in range(room_width):
                    x = room_x * room_width + local_x
                    component = result.labels[z][x]
                    if component < 0:
                        tokens.append(".")
                    else:
                        tokens.append(str(result.levels[component]))
                        horizontal_cells += 1
                lines.append(f"room-level-row {room_x} {room_y} {local_y}  " + " ".join(tokens))
    return lines, horizontal_cells, (map_width // room_width) * (map_height // room_height)


def write_generated(output: pathlib.Path, seed_lines: list[str], supports: list[str], levels: list[str],
                    facades: list[str]) -> None:
    lines = [
        "# OFFLINE TERRAIN HYPOTHESIS — do not commit or load in the product.",
        "# Source: FFA map-$00 connected cliff/vine contours; no AoM data is used.",
        "# Each projected facade row contributes one relative terrain level.",
        "# Complete committed room topologies and their stable support names remain exact overrides.",
        "",
        *seed_lines,
        "",
        *supports,
        "",
        *levels,
        "",
        *facades,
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
    runs = facade_runs(result, grid, wall_metatiles | vine_metatiles)
    facade_lines, facade_cells, skipped_facade_cells = format_room_facades(runs, authored_rooms)
    if not facade_lines or facade_cells == 0:
        raise RuntimeError("FFA contour derivation exercised no room-owned facade strips")
    level_lines, horizontal_cells, level_rooms = format_room_levels(result)
    if level_rooms != rooms.width * rooms.height or horizontal_cells + result.wall_cells != len(grid) * len(grid[0]):
        raise RuntimeError("connected levels do not cover every horizontal or facade cell exactly once")
    write_generated(output, seed_lines, format_supports(supports, closure="facades"), level_lines, facade_lines)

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
    print(f"levels: {horizontal_cells} horizontal cell(s) carried into {level_rooms}/{rooms.width * rooms.height} "
          "room views; facade cells retain semantic wall ownership")
    print(f"facades: {len(runs)} direct source run(s), {facade_cells} cell(s) emitted in "
          f"{len(facade_lines)} room strip(s), {skipped_facade_cells} cell(s) owned by exact rooms")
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

    picture = [list("....."), list("#####"), list("#####"), list(".....")]
    grid = [[1 if cell == "#" else 0 for cell in row] for row in picture]
    from ffa_contours import derive_contours
    contours = derive_contours(grid, {1})
    runs = facade_runs(contours, grid, {1})
    lines, emitted, skipped = format_room_facades(runs, set())
    assert runs == [(x, 1, 3, 2) for x in range(5)]
    assert len(lines) == 5 and emitted == 10 and skipped == 0

    room_grid = [[0] * 10 for _ in range(8)]
    room_grid[1] = [1] * 10
    room_contours = derive_contours(room_grid, {1})
    level_lines, horizontal, rooms = format_room_levels(room_contours)
    assert len(level_lines) == 8 and horizontal == 70 and rooms == 1
    assert level_lines[0].endswith("1 1 1 1 1 1 1 1 1 1")
    assert level_lines[1].endswith(". . . . . . . . . .")
    assert level_lines[2].endswith("0 0 0 0 0 0 0 0 0 0")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src/world/outdoor_metatile_classes.def")
    parser.add_argument("--seed", type=pathlib.Path,
                        default=PROJECT_ROOT / "data/diorama/terrain/00-map.terrain")
    parser.add_argument("--output", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/raw/ffa-contour-diagnostic/00-map.terrain")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: nested contour depths and complete room-level emission preserved exact levels, extents, "
              "and wall ownership (10/10 checks passed)")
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
