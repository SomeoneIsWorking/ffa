#!/usr/bin/env python3
"""Measure FFA's connected cliff contours and render a level overlay.

This is an instrument before it is a generator: it refuses if any horizontal component has no
descending contour path, reports every denominator, and draws detected levels over the trusted
ROM-derived connected map for visual falsification.
"""
from __future__ import annotations

import argparse
import pathlib
import sys

PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
EXTRACT_DIR = pathlib.Path(__file__).resolve().parent / "extract"
sys.path.insert(0, str(EXTRACT_DIR))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from contact_sheet import ROOM_PX_H, ROOM_PX_W, compose, connected_bounds, point_arg, room_grid  # noqa: E402
from dump_room import dx_colour, render_room, write_png                                      # noqa: E402
from ffa_contours import derive_contours, load_wall_metatiles, selftest                      # noqa: E402
from ffa_rom import (RomError, map_arg, read_map_headers, read_map_rooms, read_metatiles,     # noqa: E402
                     resolve_rom)


def decode_connected_grid(rom, header, rooms) -> list[list[int]]:
    result = []
    for room_y in range(rooms.height):
        rows = [[] for _ in range(8)]
        for room_x in range(rooms.width):
            tiles = room_grid(rom, header, rooms, room_x, room_y)
            for y in range(8):
                rows[y].extend(tiles[y * 10:(y + 1) * 10])
        result.extend(rows)
    return result


def render_source_map(rom, header, rooms, image: bytes, bounds: tuple[int, int, int, int]) \
        -> list[bytes]:
    x0, y0, x1, y1 = bounds
    metatiles = read_metatiles(rom, header)
    cells = []
    for room_y in range(y0, y1):
        for room_x in range(x0, x1):
            tiles = room_grid(rom, header, rooms, room_x, room_y)
            rgb = render_room(rom, header, metatiles, tiles,
                              dx_colour(image, header.index, room_x, room_y))
            cells.append((header.index, room_x, room_y, rgb))
    return compose(cells, x1 - x0, y1 - y0)


def overlay_levels(source: list[bytes], result, bounds: tuple[int, int, int, int]) -> list[bytes]:
    room_x0, room_y0, room_x1, room_y1 = bounds
    cell_x0, cell_z0 = room_x0 * 10, room_y0 * 8
    cell_x1, cell_z1 = room_x1 * 10, room_y1 * 8
    width = (cell_x1 - cell_x0) * 16
    output = [bytearray(row) for row in source]
    colours = ((64, 208, 255), (255, 208, 64), (255, 96, 96), (192, 112, 255), (96, 240, 128))
    for z in range(cell_z0, cell_z1):
        for x in range(cell_x0, cell_x1):
            component = result.labels[z][x]
            if component < 0 or component == result.base_component:
                continue
            level = result.levels[component]
            colour = colours[(level - 1) % len(colours)]
            local_x, local_z = x - cell_x0, z - cell_z0
            for py in range(local_z * 16, (local_z + 1) * 16):
                row = output[py]
                for px in range(local_x * 16, (local_x + 1) * 16):
                    at = px * 3
                    border = (
                        px % 16 < 2 or px % 16 >= 14 or py % 16 < 2 or py % 16 >= 14
                    )
                    weight = 3 if border else 1
                    for channel in range(3):
                        row[at + channel] = (row[at + channel] * (4 - weight) + colour[channel] * weight) // 4
    if len(output) != (cell_z1 - cell_z0) * 16 or any(len(row) != width * 3 for row in output):
        raise ValueError("overlay dimensions changed while colouring contour cells")
    return [bytes(row) for row in output]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom")
    parser.add_argument("--map", type=map_arg, default=0)
    parser.add_argument("--center", type=point_arg)
    parser.add_argument("--radius", type=int)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch" / "screenshots" / "ffa-contours.png")
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src" / "world" / "outdoor_metatile_classes.def")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: nested 10/6/4-cell terraces resolved to levels 6/4/5 from contour depth "
              "and all 112 facade cells were counted (5/5 checks passed)")
        return 0
    if args.radius is not None and args.center is None:
        parser.error("--radius requires --center")

    try:
        rom, source, note = resolve_rom(args.rom)
        header = read_map_headers(rom)[args.map]
        rooms = read_map_rooms(rom, header)
        bounds = connected_bounds(rooms.width, rooms.height, args.center, args.radius)
        grid = decode_connected_grid(rom, header, rooms)
        wall_metatiles = load_wall_metatiles(args.class_def)
        vine_metatiles = {
            index for index, metatile in enumerate(read_metatiles(rom, header))
            if (metatile.attr_a | metatile.attr_b << 8) & 0x0800
        }
        result = derive_contours(grid, wall_metatiles | vine_metatiles)
        source_rows = render_source_map(rom, header, rooms, bytes(rom.data), bounds)
        rows = overlay_levels(source_rows, result, bounds)
        width, height = (bounds[2] - bounds[0]) * ROOM_PX_W, (bounds[3] - bounds[1]) * ROOM_PX_H
        write_png(args.out, rows, width, height)
    except (FileNotFoundError, IndexError, RomError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    level_counts = {}
    for component, level in zip(result.components, result.levels):
        level_counts[level] = level_counts.get(level, 0) + len(component)
    x0, y0, x1, y1 = bounds
    print(f"wrote {args.out} — map ${args.map:02x} rooms ({x0},{y0})..({x1 - 1},{y1 - 1}), "
          f"{width}x{height}px")
    print(f"  source: {source}; map grid {len(grid[0])}x{len(grid)} = "
          f"{len(grid[0]) * len(grid)} cells")
    print(f"  facades: {result.wall_cells} cells from {len(wall_metatiles)} cliff + "
          f"{len(vine_metatiles)} ROM-attribute vine metatiles")
    tight_edges = sum(result.levels[high] == result.levels[low] + depth
                      for high, low, depth in result.edges)
    print(f"  topology: {len(result.components)} horizontal components, "
          f"{len(result.edges)} directed descent candidates ({tight_edges} shortest-path edges), "
          f"base component {result.base_component}, "
          f"{len(result.levels)}/{len(result.components)} reached")
    print("  horizontal cells by relative level: " +
          ", ".join(f"{level}:{count}" for level, count in sorted(level_counts.items())))
    cell_x0, cell_z0, cell_x1, cell_z1 = x0 * 10, y0 * 8, x1 * 10, y1 * 8
    visible_components = []
    for component_id, component in enumerate(result.components):
        visible = sum(cell_x0 <= x < cell_x1 and cell_z0 <= z < cell_z1 for x, z in component)
        if visible and component_id != result.base_component:
            visible_components.append((component_id, len(component), visible, result.levels[component_id]))
    print("  elevated components intersecting crop: " +
          ", ".join(f"#{component} area={area} visible={visible} level={level}"
                    for component, area, visible, level in visible_components))
    if note:
        print(f"  WARNING: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
