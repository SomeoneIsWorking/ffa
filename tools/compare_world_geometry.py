#!/usr/bin/env python3
"""Render FFA and AoM/Vita overworld geometry through one full-map projection.

FFA's map picture is an orthographic elevation projection: a horizontal cap painted at source row
``z`` and relative level ``h`` belongs at world row ``z + h``.  AoM geometry is normalized by the
measured 30-units-per-FFA-cell scale, with no room or origin offset, and clipped to FFA's 160x128
map.  Both panels reuse the exact same ``View``; AoM filename cells never constrain selection.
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

from aom_vita_geometry import extract_collision_meshes, extract_visual_meshes  # noqa: E402
from derive_ffa_terrain import decode_connected_grid                          # noqa: E402
from ffa_contours import derive_contours, load_wall_metatiles                 # noqa: E402
from ffa_rom import (RomError, read_map_headers, read_map_rooms,               # noqa: E402
                     read_metatiles, resolve_rom)
from geometry_preview import (BACKGROUND, Mesh, clip_meshes, fit_view,         # noqa: E402
                              rasterize, transform_meshes, write_png)
from terrain_topology import (AOM_UNITS_PER_CELL, MAP_CELLS_H, MAP_CELLS_W,  # noqa: E402
                              VOXELS_PER_CELL, pack_rectangles,
                              parse_seed_supports)


def _quad(vertices: list[tuple[float, float, float]], faces: list[tuple[int, int, int]],
          points: tuple[tuple[float, float, float], ...]) -> None:
    start = len(vertices)
    vertices.extend(points)
    faces.extend(((start, start + 1, start + 2), (start, start + 2, start + 3)))


def build_ffa_envelope(result, width: int, height: int) -> tuple[Mesh, dict[str, int]]:
    """Build a compact step mesh after undoing FFA's source-picture elevation projection."""
    levels = [[0] * width for _ in range(height)]
    source_elevated = projected_elevated = clipped_elevated = 0
    for component_id, component in enumerate(result.components):
        level = result.levels[component_id]
        if component_id == result.base_component or level <= 0:
            continue
        for x, source_z in component:
            source_elevated += 1
            world_z = source_z + level
            if not (0 <= x < width and 0 <= world_z < height):
                clipped_elevated += 1
                continue
            levels[world_z][x] = max(levels[world_z][x], level)
            projected_elevated += 1

    vertices: list[tuple[float, float, float]] = []
    faces: list[tuple[int, int, int]] = []
    wall_quads = 0
    directions = (
        (-1, 0, lambda x, z, top, low: ((x, low, z), (x, top, z), (x, top, z + 1), (x, low, z + 1))),
        (1, 0, lambda x, z, top, low: ((x + 1, low, z + 1), (x + 1, top, z + 1),
                                       (x + 1, top, z), (x + 1, low, z))),
        (0, -1, lambda x, z, top, low: ((x + 1, low, z), (x + 1, top, z),
                                        (x, top, z), (x, low, z))),
        (0, 1, lambda x, z, top, low: ((x, low, z + 1), (x, top, z + 1),
                                       (x + 1, top, z + 1), (x + 1, low, z + 1))),
    )
    for z in range(height):
        for x in range(width):
            top = levels[z][x]
            _quad(vertices, faces, ((x, top, z), (x, top, z + 1),
                                    (x + 1, top, z + 1), (x + 1, top, z)))
            for dx, dz, wall in directions:
                nx, nz = x + dx, z + dz
                adjacent = levels[nz][nx] if 0 <= nx < width and 0 <= nz < height else 0
                if top <= adjacent:
                    continue
                _quad(vertices, faces, wall(x, z, top, adjacent))
                wall_quads += 1
    return Mesh("ffa-map-00", tuple(vertices), tuple(faces)), {
        "source_elevated": source_elevated,
        "projected_elevated": projected_elevated,
        "clipped_elevated": clipped_elevated,
        "wall_quads": wall_quads,
    }


def build_generated_envelope(path: pathlib.Path, width: int, height: int) \
        -> tuple[Mesh, dict[str, int]]:
    """Preview the private runtime support cache without copying game bytes into the output."""
    _, occupied = parse_seed_supports(path, world_space=True)
    rectangles = pack_rectangles(occupied)
    vertices: list[tuple[float, float, float]] = []
    faces: list[tuple[int, int, int]] = []
    _quad(vertices, faces, ((0.0, 0.0, 0.0), (0.0, 0.0, float(height)),
                            (float(width), 0.0, float(height)), (float(width), 0.0, 0.0)))
    for rectangle in rectangles:
        x0 = min(point[0] for point in rectangle.outline) / VOXELS_PER_CELL
        x1 = max(point[0] for point in rectangle.outline) / VOXELS_PER_CELL
        z0 = min(point[1] for point in rectangle.outline) / VOXELS_PER_CELL
        z1 = max(point[1] for point in rectangle.outline) / VOXELS_PER_CELL
        top = rectangle.level_quarters / VOXELS_PER_CELL
        _quad(vertices, faces, ((x0, top, z0), (x0, top, z1),
                                (x1, top, z1), (x1, top, z0)))
        _quad(vertices, faces, ((x0, 0.0, z0), (x0, top, z0),
                                (x0, top, z1), (x0, 0.0, z1)))
        _quad(vertices, faces, ((x1, 0.0, z1), (x1, top, z1),
                                (x1, top, z0), (x1, 0.0, z0)))
        _quad(vertices, faces, ((x1, 0.0, z0), (x1, top, z0),
                                (x0, top, z0), (x0, 0.0, z0)))
        _quad(vertices, faces, ((x0, 0.0, z1), (x0, top, z1),
                                (x1, top, z1), (x1, 0.0, z1)))
    return Mesh("ffa-private-runtime-terrain", tuple(vertices), tuple(faces)), {
        "occupied_voxels": sum(len(cells) for cells in occupied.values()),
        "rectangles": len(rectangles),
        "wall_quads": len(rectangles) * 4,
    }


def combine_rows(left: list[bytes], right: list[bytes], width: int, divider: int = 8) -> list[bytes]:
    if len(left) != len(right) or any(len(row) != width * 3 for row in left + right):
        raise ValueError("comparison panels do not have identical dimensions")
    separator = bytes((236, 236, 230)) * divider
    return [left_row + separator + right_row for left_row, right_row in zip(left, right)]


def difference_rows(left: list[bytes], right: list[bytes]) -> list[bytes]:
    if len(left) != len(right) or any(len(a) != len(b) for a, b in zip(left, right)):
        raise ValueError("difference panels do not have identical dimensions")
    result = []
    for left_row, right_row in zip(left, right):
        row = bytearray(len(left_row))
        for offset in range(0, len(row), 3):
            left_background = left_row[offset:offset + 3] == BACKGROUND
            right_background = right_row[offset:offset + 3] == BACKGROUND
            if left_background and right_background:
                colour = BACKGROUND
            elif left_background:
                colour = bytes((55, 210, 235))
            elif right_background:
                colour = bytes((235, 65, 170))
            else:
                difference = sum(abs(left_row[offset + channel] - right_row[offset + channel])
                                 for channel in range(3)) // 3
                colour = bytes((difference, difference, difference))
            row[offset:offset + 3] = colour
        result.append(bytes(row))
    return result


def selftest() -> None:
    class Result:
        components = (frozenset({(0, 0)}), frozenset({(2, 3)}))
        levels = (0, 4)
        base_component = 0

    mesh, stats = build_ffa_envelope(Result(), 8, 8)
    elevated = [point for point in mesh.vertices if point[1] == 4]
    assert elevated and min(point[2] for point in elevated) == 7
    assert stats == {"source_elevated": 1, "projected_elevated": 1,
                     "clipped_elevated": 0, "wall_quads": 4}
    rows = [BACKGROUND * 2]
    assert len(combine_rows(rows, rows, 2)[0]) == (2 + 8 + 2) * 3
    assert difference_rows(rows, rows) == rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=pathlib.Path,
                        help="Vita sk1.mpk (or set AOM_VITA_ARCHIVE)")
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM checkout supplying evidenced asset parsers (or set AOM_REPO)")
    parser.add_argument("--rom", help="base FFA ROM (or set FFA_ROM)")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--aom-kind", choices=("collision", "visual"), default="collision")
    parser.add_argument("--ffa-terrain", type=pathlib.Path,
                        help="private generated MM-map.terrain to compare instead of the FFA-only contour result")
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/ffa-aom-full-world.png")
    parser.add_argument("--diff-out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/ffa-aom-full-world-diff.png")
    parser.add_argument("--width", type=int, default=1200)
    parser.add_argument("--height", type=int, default=900)
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src/world/outdoor_metatile_classes.def")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: FFA level four unprojected from source z=3 to world z=7, emitted four "
              "boundary walls, and shared-panel composition stayed exact (4/4 checks passed)")
        return 0

    try:
        archive = args.archive or (pathlib.Path(os.environ["AOM_VITA_ARCHIVE"])
                                   if "AOM_VITA_ARCHIVE" in os.environ else None)
        aom_repo = args.aom_repo or (pathlib.Path(os.environ["AOM_REPO"])
                                     if "AOM_REPO" in os.environ else None)
        if archive is None or not archive.is_file():
            raise ValueError("--archive or AOM_VITA_ARCHIVE must name the Vita sk1.mpk")
        if aom_repo is None or not aom_repo.is_dir():
            raise ValueError("--aom-repo or AOM_REPO must name the AoM tooling checkout")
        rom, rom_source, note = resolve_rom(args.rom)
        header = read_map_headers(rom)[args.map]
        rooms = read_map_rooms(rom, header)
        if rooms.width * 10 != MAP_CELLS_W or rooms.height * 8 != MAP_CELLS_H:
            raise ValueError(f"FFA map ${args.map:02x} is {rooms.width}x{rooms.height} rooms, "
                             f"expected {MAP_CELLS_W // 10}x{MAP_CELLS_H // 8}")
        grid = decode_connected_grid(rom, header, rooms)
        walls = load_wall_metatiles(args.class_def)
        vines = {index for index, metatile in enumerate(read_metatiles(rom, header))
                 if (metatile.attr_a | metatile.attr_b << 8) & 0x0800}
        contours = derive_contours(grid, walls | vines)
        if args.ffa_terrain is not None:
            if not args.ffa_terrain.is_file():
                raise ValueError(f"private FFA terrain cache does not exist: {args.ffa_terrain}")
            ffa_mesh, ffa_stats = build_generated_envelope(args.ffa_terrain, MAP_CELLS_W, MAP_CELLS_H)
            ffa_source = f"private runtime terrain {args.ffa_terrain}"
        else:
            ffa_mesh, ffa_stats = build_ffa_envelope(contours, MAP_CELLS_W, MAP_CELLS_H)
            ffa_source = "FFA-only contour projection"

        extractor = extract_collision_meshes if args.aom_kind == "collision" else extract_visual_meshes
        raw_aom, entry_count, aom_grid = extractor(archive, aom_repo, args.map)
        normalized = transform_meshes(
            raw_aom, lambda point: tuple(value / AOM_UNITS_PER_CELL for value in point))
        aom_meshes = clip_meshes(normalized, (0.0, 0.0, MAP_CELLS_W, MAP_CELLS_H))
        all_points = list(ffa_mesh.vertices) + [point for mesh in aom_meshes for point in mesh.vertices]
        view = fit_view(all_points, args.width, args.height)
        ffa_rows, ffa_drawn, ffa_view = rasterize([ffa_mesh], args.width, args.height, view)
        aom_rows, aom_drawn, aom_view = rasterize(aom_meshes, args.width, args.height, view)
        if ffa_view is not view or aom_view is not view or ffa_drawn == 0 or aom_drawn == 0:
            raise ValueError("shared full-world projection did not receive both non-empty sources")
        combined = combine_rows(ffa_rows, aom_rows, args.width)
        write_png(args.out, combined, args.width * 2 + 8, args.height)
        write_png(args.diff_out, difference_rows(ffa_rows, aom_rows), args.width, args.height)
    except (FileNotFoundError, IndexError, OSError, RomError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    raw_aom_faces = sum(len(mesh.faces) for mesh in raw_aom)
    clipped_aom_faces = sum(len(mesh.faces) for mesh in aom_meshes)
    print(f"FFA map ${args.map:02x}: {rooms.width * rooms.height}/{rooms.width * rooms.height} rooms, "
          f"{len(grid[0])}x{len(grid)} cells from {rom_source}")
    if args.ffa_terrain is None:
        print(f"FFA projection: {ffa_stats['source_elevated']} elevated source cells -> "
              f"{ffa_stats['projected_elevated']} world cells using world_z=source_z+level; "
              f"{ffa_stats['clipped_elevated']} outside the canonical crop; "
              f"{ffa_stats['wall_quads']} wall quads")
    else:
        print(f"FFA projection: {ffa_source}; {ffa_stats['occupied_voxels']} occupied quarter-cell voxels "
              f"repacked losslessly into {ffa_stats['rectangles']} preview rectangles and "
              f"{ffa_stats['wall_quads']} wall quads")
    print(f"AoM Vita: {entry_count} archive entries scanned, {len(raw_aom)}/{aom_grid[0] * aom_grid[1]} "
          f"M{args.map:04d} {args.aom_kind} meshes ({aom_grid[0]}x{aom_grid[1]}); "
          f"{raw_aom_faces} source triangles -> {clipped_aom_faces} inside FFA's 160x128 crop")
    print(f"registration: AoM/30, identity X/Z origin and orientation, appended south row clipped; "
          f"one View scale={view.scale:.6g} offset=({view.offset_x:.6g},{view.offset_y:.6g})")
    print(f"raster: FFA {ffa_drawn}/{len(ffa_mesh.faces)} and AoM {aom_drawn}/{clipped_aom_faces} "
          f"non-degenerate triangles reached {args.width}x{args.height} panels")
    print(f"wrote shared-view comparison {args.out} and residual {args.diff_out}")
    if note:
        print(f"WARNING: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
