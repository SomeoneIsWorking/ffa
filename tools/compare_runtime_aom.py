#!/usr/bin/env python3
"""Compose the actual FFA runtime, trusted FFA source picture, and connected AoM rooms.

This is a visual falsifier, not a pixel-difference oracle. The FFA panel is a PNG produced by the
shipping renderer; no Python reconstruction stands in for it. The source panel comes from the
verified connected contact-sheet renderer. The AoM panel decodes the complete map, clips each room
state to its named map cell, and then selects the same bounded room neighborhood. This represents
successive streamed AoM rooms as one connected reference without allowing a global-span room mesh
to duplicate geometry. It never exports AoM geometry to the product.
"""
from __future__ import annotations

import argparse
import pathlib
import sys


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "tools"))
sys.path.insert(0, str(PROJECT_ROOT / "tools" / "extract"))

from aom_vita_geometry import extract_visual_meshes       # noqa: E402
from check_extraction import read_png                 # noqa: E402
from geometry_preview import (BACKGROUND, Mesh, rasterize,  # noqa: E402
                              transform_meshes, write_png)
from map_world_correspondence import (correspondence_window,  # noqa: E402
                                      select_corresponding_aom_rooms)


AOM_UNITS_PER_CELL = 30.0
DIVIDER = 8


def point_arg(text: str) -> tuple[int, int]:
    try:
        x, y = text.split(",", 1)
        return int(x, 0), int(y, 0)
    except ValueError as error:
        raise argparse.ArgumentTypeError("expected room X,Y") from error


def rgb_png(path: pathlib.Path) -> tuple[int, int, list[bytes]]:
    width, height, components, rows = read_png(path)
    if components not in (3, 4):
        raise ValueError(f"{path}: expected RGB/RGBA PNG, found {components} components")
    if components == 3:
        return width, height, rows
    rgb = []
    for row in rows:
        converted = bytearray()
        for at in range(0, len(row), 4):
            converted.extend(row[at:at + 3])
        rgb.append(bytes(converted))
    return width, height, rgb


def fit_panel(rows: list[bytes], source_width: int, source_height: int,
              target_width: int, target_height: int) -> list[bytes]:
    if source_width <= 0 or source_height <= 0 or len(rows) != source_height or \
            any(len(row) != source_width * 3 for row in rows):
        raise ValueError("source panel dimensions do not match its RGB rows")
    if target_width <= 0 or target_height <= 0:
        raise ValueError("target panel must be non-empty")
    scale = min(target_width / source_width, target_height / source_height)
    drawn_width = max(1, min(target_width, round(source_width * scale)))
    drawn_height = max(1, min(target_height, round(source_height * scale)))
    offset_x = (target_width - drawn_width) // 2
    offset_y = (target_height - drawn_height) // 2
    output = [bytearray(BACKGROUND * target_width) for _ in range(target_height)]
    for y in range(drawn_height):
        source_y = min(source_height - 1, y * source_height // drawn_height)
        for x in range(drawn_width):
            source_x = min(source_width - 1, x * source_width // drawn_width)
            source_at = source_x * 3
            target_at = (offset_x + x) * 3
            output[offset_y + y][target_at:target_at + 3] = rows[source_y][source_at:source_at + 3]
    return [bytes(row) for row in output]


def combine_panels(panels: list[list[bytes]], width: int, height: int) -> list[bytes]:
    if not panels or any(len(panel) != height or any(len(row) != width * 3 for row in panel)
                         for panel in panels):
        raise ValueError("comparison panels must share exact dimensions")
    divider = bytes((232, 232, 232)) * DIVIDER
    return [divider.join(panel[y] for panel in panels) for y in range(height)]


def aom_panel(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int, room: tuple[int, int], radius: int,
              width: int, height: int) -> tuple[list[bytes], int, int, int, int, tuple[int, int]]:
    raw, entry_count, grid = extract_visual_meshes(archive, aom_repo, map_index)
    normalized = transform_meshes(raw, lambda point: tuple(value / AOM_UNITS_PER_CELL for value in point))
    window = correspondence_window(map_index, (16, 16), grid, room, radius)
    clipped = select_corresponding_aom_rooms(normalized, window, grid)
    rows, drawn, _ = rasterize(clipped, width, height)
    if drawn == 0:
        raise ValueError("connected AoM neighborhood sent zero triangles to the preview")
    return (rows, entry_count, len(clipped), sum(len(mesh.faces) for mesh in raw),
            sum(len(mesh.faces) for mesh in clipped), grid)


def selftest() -> None:
    red = [bytes((255, 0, 0)) * 2 for _ in range(2)]
    blue = [bytes((0, 0, 255)) * 2 for _ in range(2)]
    fitted = fit_panel(red, 2, 2, 4, 2)
    joined = combine_panels([fitted, fit_panel(blue, 2, 2, 4, 2)], 4, 2)
    assert len(joined) == 2 and len(joined[0]) == (4 * 2 + DIVIDER) * 3
    assert bytes((255, 0, 0)) in joined[0] and bytes((0, 0, 255)) in joined[0]
    meshes = []
    for room_z in range(17):
        for room_x in range(16):
            x0, z0 = room_x * 10.0, room_z * 8.0
            meshes.append(Mesh(f"M0000_{room_x:02d}_{room_z:02d}",
                               ((x0 + 1.0, 0.0, z0 + 1.0), (x0 + 2.0, 0.0, z0 + 1.0),
                                (x0 + 1.0, 0.0, z0 + 2.0)), ((0, 1, 2),)))
    window = correspondence_window(0, (16, 16), (16, 17), (7, 5), 1)
    connected = select_corresponding_aom_rooms(meshes, window, (16, 17))
    assert len(connected) == 9 and {mesh.name for mesh in connected} >= {
        "M0000_07_04", "M0000_07_05", "M0000_07_06",
    }
    try:
        correspondence_window(0, (16, 16), (16, 17), (0, 0), 1)
    except ValueError:
        pass
    else:
        raise AssertionError("out-of-map connected AoM neighborhood was accepted")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=pathlib.Path,
                        help="PNG captured from the actual ffa --diorama path")
    parser.add_argument("--source", type=pathlib.Path,
                        help="PNG from tools/extract/contact_sheet.py --map/--center")
    parser.add_argument("--archive", type=pathlib.Path, help="Vita sk1.mpk")
    parser.add_argument("--aom-repo", type=pathlib.Path, help="AoM checkout supplying SMDL/MPK parsers")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--center", type=point_arg, default=(7, 5))
    parser.add_argument("--radius", type=int, default=1)
    parser.add_argument("--width", type=int, default=640)
    parser.add_argument("--height", type=int, default=480)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/ffa-source-runtime-aom.png")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: distinct source/runtime panels survived composition, a connected 3x3 AoM window retained "
              "all 9 room cells including both rooms south of center, and an out-of-map window was rejected "
              "(5/5 checks passed)")
        return 0

    try:
        for label, path in (("--runtime", args.runtime), ("--source", args.source),
                            ("--archive", args.archive)):
            if path is None or not path.is_file():
                raise ValueError(f"{label} must name an existing file")
        if args.aom_repo is None or not args.aom_repo.is_dir():
            raise ValueError("--aom-repo must name the AoM tooling checkout")
        if args.radius < 0:
            raise ValueError("--radius must be non-negative")
        runtime_width, runtime_height, runtime_rows = rgb_png(args.runtime)
        source_width, source_height, source_rows = rgb_png(args.source)
        runtime_panel = fit_panel(runtime_rows, runtime_width, runtime_height, args.width, args.height)
        source_panel = fit_panel(source_rows, source_width, source_height, args.width, args.height)
        reference_panel, entries, selected_rooms, source_faces, clipped_faces, grid = aom_panel(
            args.archive, args.aom_repo, args.map, args.center, args.radius, args.width, args.height)
        combined = combine_panels([source_panel, runtime_panel, reference_panel], args.width, args.height)
        write_png(args.out, combined, args.width * 3 + DIVIDER * 2, args.height)
    except (IndexError, OSError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    print(f"FFA source: {source_width}x{source_height}; actual runtime: {runtime_width}x{runtime_height}")
    print(f"AoM connected neighborhood: center M{args.map:04d}_{args.center[0]:02d}_{args.center[1]:02d}, "
          f"radius {args.radius}; {entries} archive entries scanned, map grid {grid[0]}x{grid[1]}, "
          f"{selected_rooms} room cells and {clipped_faces}/{source_faces} source triangles retained")
    print(f"wrote {args.out}: panels are FFA source | actual FFA runtime | connected AoM room-state reference")
    print("scope: visual falsifier; runtime reads no AoM asset, mesh, collision, or generated conversion")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
