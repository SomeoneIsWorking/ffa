#!/usr/bin/env python3
"""Build and preview a connected AoM/Vita room neighborhood in authored world coordinates.

The room meshes already contain their map-space positions.  This tool deliberately does not add
the filename's room origin a second time.  Outputs contain user-supplied game geometry and therefore
belong under the gitignored ``scratch/`` tree.
"""
from __future__ import annotations

import argparse
import os
import pathlib

from aom_vita_geometry import clip_visual_room_ownership, extract_visual_meshes, map_entries
from geometry_preview import Mesh, clip_meshes, rasterize, write_obj, write_png


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
AOM_ROOM_WIDTH = 300.0
AOM_ROOM_DEPTH = 240.0

def room_names(map_index: int, center: tuple[int, int], radius: int) -> list[str]:
    if radius < 0:
        raise ValueError("radius must be non-negative")
    cx, cy = center
    if cx - radius < 0 or cy - radius < 0:
        raise ValueError("connected neighborhood extends below room coordinate zero")
    return [
        f"M{map_index:04d}_{x:02d}_{y:02d}"
        for y in range(cy - radius, cy + radius + 1)
        for x in range(cx - radius, cx + radius + 1)
    ]


def point_arg(text: str) -> tuple[int, int]:
    try:
        x, y = text.split(",", 1)
        return int(x, 0), int(y, 0)
    except ValueError as error:
        raise argparse.ArgumentTypeError("expected X,Y") from error


def selftest() -> None:
    back = Mesh("back", ((0.0, 0.0, 0.0), (3.0, 0.0, 0.0), (0.0, 3.0, 0.0)), ((0, 1, 2),))
    front = Mesh("front", ((0.0, 0.0, 1.0), (3.0, 0.0, 1.0), (0.0, 3.0, 1.0)), ((0, 1, 2),))
    rows, drawn, _ = rasterize([back, front], 128, 96)
    non_background = sum(pixel != bytes((18, 22, 27))
                         for row in rows for pixel in (row[index:index + 3]
                                                       for index in range(0, len(row), 3)))
    assert drawn == 2 and non_background > 100, (drawn, non_background)
    assert room_names(0, (7, 5), 1)[4] == "M0000_07_05"
    clipped = clip_meshes([Mesh("clip", ((-1.0, 0.0, 0.0), (2.0, 0.0, 0.0),
                                         (0.0, 0.0, 2.0)), ((0, 1, 2),))],
                          (0.0, 0.0, 1.0, 1.0))
    assert all(0.0 <= point[0] <= 1.0 and 0.0 <= point[2] <= 1.0
               for point in clipped[0].vertices)
    entries = [(f"sk1/M0000_{x:02d}_{y:02d}.smdl", 0, 0, 0, 0)
               for y in range(2) for x in range(2)]
    matched, map_width, map_height = map_entries(entries, 0, "smdl")
    assert len(matched) == 4 and (map_width, map_height) == (2, 2)
    try:
        map_entries(entries[:-1], 0, "smdl")
    except ValueError as error:
        assert "sparse" in str(error)
    else:
        raise AssertionError("sparse complete-map geometry was accepted")
    left = Mesh("M0000_00_00", ((0.0, 0.0, 0.0), (20.0, 0.0, 0.0),
                                  (0.0, 0.0, 8.0)), ((0, 1, 2),))
    right = Mesh("M0000_01_00", ((0.0, 1.0, 0.0), (20.0, 1.0, 0.0),
                                   (20.0, 1.0, 8.0)), ((0, 1, 2),))
    owned = clip_visual_room_ownership([left, right], 0, 10.0, 8.0, 2, 1)
    assert all((point[0] <= 10.0 if mesh.name.endswith("00_00") else point[0] >= 10.0)
               for mesh in owned for point in mesh.vertices)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=pathlib.Path,
                        help="Vita sk1.mpk (or set AOM_VITA_ARCHIVE)")
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM checkout supplying evidenced MPK/SMDL parsers (or set AOM_REPO)")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--center", type=point_arg, default=(7, 5))
    parser.add_argument("--radius", type=int, default=1)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/aom-vita-00-07-05.png")
    parser.add_argument("--obj-out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/raw/aom-vita-00-07-05.obj")
    parser.add_argument("--width", type=int, default=960)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: overlapping near/far triangles both rasterized, preview was non-empty, "
              "a 3x3 name grid kept its center, crop clipping retained no outside vertex, and "
              "complete-map discovery accepted 4/4 cells while rejecting a sparse 3/4 grid, and "
              "mosaic ownership removed cross-cell overlap (7/7 checks passed)")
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
        requested_cells = room_names(args.map, args.center, args.radius)
        raw_meshes, entry_count, map_grid = extract_visual_meshes(archive, aom_repo, args.map)
        cx, cy = args.center
        crop_bounds = ((cx - args.radius) * AOM_ROOM_WIDTH,
                       (cy - args.radius) * AOM_ROOM_DEPTH,
                       (cx + args.radius + 1) * AOM_ROOM_WIDTH,
                       (cy + args.radius + 1) * AOM_ROOM_DEPTH)
        owned_meshes = clip_visual_room_ownership(raw_meshes, args.map, AOM_ROOM_WIDTH, AOM_ROOM_DEPTH,
                                                  map_grid[0], map_grid[1])
        meshes = clip_meshes(owned_meshes, crop_bounds)
        rows, drawn, _ = rasterize(meshes, args.width, args.height)
        if drawn == 0:
            raise ValueError(f"0/{sum(len(mesh.faces) for mesh in meshes)} triangles reached the preview")
        write_png(args.out, rows, args.width, args.height)
        write_obj(args.obj_out, meshes)
    except (OSError, ValueError, IndexError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    vertices = sum(len(mesh.vertices) for mesh in meshes)
    faces = sum(len(mesh.faces) for mesh in meshes)
    raw_faces = sum(len(mesh.faces) for mesh in raw_meshes)
    xs = [point[0] for mesh in meshes for point in mesh.vertices]
    ys = [point[1] for mesh in meshes for point in mesh.vertices]
    zs = [point[2] for mesh in meshes for point in mesh.vertices]
    print(f"Vita archive: {entry_count} entries scanned, {len(raw_meshes)}/{map_grid[0] * map_grid[1]} "
          f"visual meshes decoded; active-room ownership retained {len(owned_meshes)}/"
          f"{map_grid[0] * map_grid[1]} cells before the {len(requested_cells)}-cell crop")
    print(f"connected geometry: {raw_faces} source triangles clipped to {faces}, {vertices} clipped "
          f"vertices, {drawn}/{faces} non-degenerate triangles reached the preview")
    print(f"authored bounds: x {min(xs):g}..{max(xs):g}, y {min(ys):g}..{max(ys):g}, "
          f"z {min(zs):g}..{max(zs):g}; no per-room translation applied")
    print(f"wrote {args.out} and private connected mesh {args.obj_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
