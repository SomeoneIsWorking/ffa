#!/usr/bin/env python3
"""Visually and numerically compare an imported AoM world cache with its source archive.

Outputs contain user-supplied game geometry and therefore belong under the gitignored ``scratch``
tree.  The source and cache are rendered with one fixed projection; geometry is also compared before
rasterization so a coincidentally similar picture cannot pass.
"""
from __future__ import annotations

import argparse
import pathlib

from compare_world_geometry import combine_rows, difference_rows
from geometry_preview import Mesh, fit_view, rasterize, write_png
from import_aom_world import (CacheRoom, WorldCache, build_cache, decode_cache, encode_cache)
from terrain_topology import Triangle


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]


def visual_mesh(cache: WorldCache, name: str) -> Mesh:
    vertices = []
    faces = []
    for room in cache.rooms:
        for triangle in room.visual:
            start = len(vertices)
            vertices.extend(triangle)
            faces.append((start, start + 1, start + 2))
    return Mesh(name, tuple(vertices), tuple(faces))


def geometry_residual(expected: WorldCache, actual: WorldCache, epsilon: float = 1.0e-5) \
        -> tuple[int, float]:
    if (expected.map_index, expected.width, expected.height, len(expected.rooms)) != \
            (actual.map_index, actual.width, actual.height, len(actual.rooms)):
        raise ValueError("cache map/grid denominator differs from the source")
    different = 0
    maximum = 0.0
    for expected_room, actual_room in zip(expected.rooms, actual.rooms):
        if (expected_room.x, expected_room.y, len(expected_room.visual), len(expected_room.collision)) != \
                (actual_room.x, actual_room.y, len(actual_room.visual), len(actual_room.collision)):
            raise ValueError(f"cache room denominator differs at {(expected_room.x, expected_room.y)}")
        for expected_triangle, actual_triangle in zip(expected_room.visual, actual_room.visual):
            for expected_point, actual_point in zip(expected_triangle, actual_triangle):
                for expected_value, actual_value in zip(expected_point, actual_point):
                    residual = abs(expected_value - actual_value)
                    maximum = max(maximum, residual)
                    different += residual > epsilon
        for expected_triangle, actual_triangle in zip(expected_room.collision, actual_room.collision):
            if expected_triangle.mask != actual_triangle.mask:
                different += 1
            for expected_point, actual_point in zip(
                    (expected_triangle.a, expected_triangle.b, expected_triangle.c),
                    (actual_triangle.a, actual_triangle.b, actual_triangle.c)):
                for expected_value, actual_value in zip(expected_point, actual_point):
                    residual = abs(expected_value - actual_value)
                    maximum = max(maximum, residual)
                    different += residual > epsilon
    return different, maximum


def selftest() -> None:
    visual = (((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0)),)
    collision = (Triangle(*visual[0], 7),)
    source = WorldCache(0, 1, 1, bytes(32), (CacheRoom(0, 0, visual, collision),))
    decoded = decode_cache(encode_cache(source))
    assert geometry_residual(source, decoded) == (0, 0.0)
    changed_visual = ((((0.0, 0.0, 0.0), (1.1, 0.0, 0.0), (0.0, 0.0, 1.0))),)
    changed = WorldCache(0, 1, 1, bytes(32), (CacheRoom(0, 0, changed_visual, collision),))
    assert geometry_residual(source, changed)[0] == 1
    print("compare_aom_world_cache selftest: exact round-trip passed and changed geometry failed")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=pathlib.Path)
    parser.add_argument("--aom-repo", type=pathlib.Path)
    parser.add_argument("--cache", type=pathlib.Path)
    parser.add_argument("--map-index", type=int, default=0)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/aom-source-cache.png")
    parser.add_argument("--diff-out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/aom-source-cache-diff.png")
    parser.add_argument("--width", type=int, default=960)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        return 0
    if args.archive is None or args.aom_repo is None or args.cache is None:
        parser.error("--archive, --aom-repo, and --cache are required unless --selftest is used")

    expected = build_cache(args.archive, args.aom_repo, args.map_index)
    actual = decode_cache(args.cache.read_bytes())
    changed, maximum = geometry_residual(expected, actual)
    if changed:
        raise ValueError(f"cache differs from source in {changed} values; maximum residual {maximum:g}")
    expected_mesh = visual_mesh(expected, "AoM source")
    actual_mesh = visual_mesh(actual, "imported cache")
    view = fit_view(list(expected_mesh.vertices) + list(actual_mesh.vertices), args.width, args.height)
    expected_rows, expected_drawn, _ = rasterize([expected_mesh], args.width, args.height, view)
    actual_rows, actual_drawn, _ = rasterize([actual_mesh], args.width, args.height, view)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    write_png(args.out, combine_rows(expected_rows, actual_rows, args.width),
              args.width * 2 + 8, args.height)
    write_png(args.diff_out, difference_rows(expected_rows, actual_rows), args.width, args.height)
    pixel_residuals = sum(left != right for left_row, right_row in zip(expected_rows, actual_rows)
                          for left, right in zip(left_row, right_row))
    print(f"source/cache geometry: {len(actual.rooms)}/{actual.width * actual.height} rooms, "
          f"{len(actual_mesh.faces)} visual triangles, 0 values beyond 1e-5, maximum float32 "
          f"residual {maximum:g}")
    print(f"shared-view raster: source {expected_drawn}, cache {actual_drawn} triangles; "
          f"{pixel_residuals} differing RGB bytes")
    print(f"wrote {args.out} and {args.diff_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
