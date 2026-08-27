#!/usr/bin/env python3
"""Compose the actual FFA runtime, trusted FFA source picture, and one AoM active-room mesh.

This is a visual falsifier, not a pixel-difference oracle. The FFA panel is a PNG produced by the
shipping renderer; no Python reconstruction stands in for it. The source panel comes from the
verified connected contact-sheet renderer. The AoM panel decodes exactly the one SMDL selected by
the named active room, then clips that mesh to the requested neighborhood. It never mosaics
mutually exclusive AoM room states and never exports AoM geometry to the product.
"""
from __future__ import annotations

import argparse
import pathlib
import sys


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT / "tools"))
sys.path.insert(0, str(PROJECT_ROOT / "tools" / "extract"))

from aom_vita_geometry import extract_visual_meshes  # noqa: E402
from check_extraction import read_png                 # noqa: E402
from geometry_preview import (BACKGROUND, Mesh, clip_meshes, rasterize,  # noqa: E402
                              transform_meshes, write_png)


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


def exact_room_mesh(meshes: list[Mesh], map_index: int, room: tuple[int, int]) -> Mesh:
    wanted = f"M{map_index:04d}_{room[0]:02d}_{room[1]:02d}"
    matched = [mesh for mesh in meshes if mesh.name == wanted]
    if len(matched) != 1:
        raise ValueError(f"AoM active room {wanted} selected {len(matched)} visual meshes, expected exactly one")
    return matched[0]


def aom_panel(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int, room: tuple[int, int], radius: int,
              width: int, height: int) -> tuple[list[bytes], int, int, int, tuple[int, int]]:
    raw, entry_count, grid = extract_visual_meshes(archive, aom_repo, map_index)
    selected = exact_room_mesh(raw, map_index, room)
    normalized = transform_meshes([selected], lambda point: tuple(value / AOM_UNITS_PER_CELL for value in point))
    x, z = room
    bounds = ((x - radius) * 10.0, (z - radius) * 8.0,
              (x + radius + 1) * 10.0, (z + radius + 1) * 8.0)
    clipped = clip_meshes(normalized, bounds)
    rows, drawn, _ = rasterize(clipped, width, height)
    return rows, entry_count, len(selected.faces), sum(len(mesh.faces) for mesh in clipped), grid


def selftest() -> None:
    red = [bytes((255, 0, 0)) * 2 for _ in range(2)]
    blue = [bytes((0, 0, 255)) * 2 for _ in range(2)]
    fitted = fit_panel(red, 2, 2, 4, 2)
    joined = combine_panels([fitted, fit_panel(blue, 2, 2, 4, 2)], 4, 2)
    assert len(joined) == 2 and len(joined[0]) == (4 * 2 + DIVIDER) * 3
    assert bytes((255, 0, 0)) in joined[0] and bytes((0, 0, 255)) in joined[0]
    meshes = [Mesh("M0000_07_04", ((0.0, 0.0, 0.0),), ())]
    assert exact_room_mesh(meshes, 0, (7, 4)).name == "M0000_07_04"
    rejected = 0
    for candidate in ([], meshes * 2):
        try:
            exact_room_mesh(candidate, 0, (7, 4))
        except ValueError:
            rejected += 1
    assert rejected == 2


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=pathlib.Path,
                        help="PNG captured from the actual ffa --diorama path")
    parser.add_argument("--source", type=pathlib.Path,
                        help="PNG from tools/extract/contact_sheet.py --map/--center")
    parser.add_argument("--archive", type=pathlib.Path, help="Vita sk1.mpk")
    parser.add_argument("--aom-repo", type=pathlib.Path, help="AoM checkout supplying SMDL/MPK parsers")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--center", type=point_arg, default=(7, 4))
    parser.add_argument("--radius", type=int, default=2)
    parser.add_argument("--width", type=int, default=640)
    parser.add_argument("--height", type=int, default=480)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/ffa-source-runtime-aom.png")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: distinct source/runtime panels survived composition, exact AoM active-room selection "
              "accepted 1/1 and rejected 0/1 plus 2/1 matches (4/4 checks passed)")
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
        reference_panel, entries, source_faces, clipped_faces, grid = aom_panel(
            args.archive, args.aom_repo, args.map, args.center, args.radius, args.width, args.height)
        combined = combine_panels([source_panel, runtime_panel, reference_panel], args.width, args.height)
        write_png(args.out, combined, args.width * 3 + DIVIDER * 2, args.height)
    except (IndexError, OSError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    print(f"FFA source: {source_width}x{source_height}; actual runtime: {runtime_width}x{runtime_height}")
    print(f"AoM active room: M{args.map:04d}_{args.center[0]:02d}_{args.center[1]:02d}; "
          f"{entries} archive entries scanned, map grid {grid[0]}x{grid[1]}, "
          f"{source_faces} source triangles -> {clipped_faces} in radius-{args.radius} view")
    print(f"wrote {args.out}: panels are FFA source | actual FFA runtime | exact AoM active-room mesh")
    print("scope: visual falsifier only; no AoM geometry or sampled height entered the product")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
