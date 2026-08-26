#!/usr/bin/env python3
"""Shared CPU projection and rasterization for offline geometry comparisons.

The comparison tools deliberately use one ``View`` for every source.  Independent auto-fit views
can make unrelated geometry appear aligned and made the old room-sized FFA/AoM screenshots
non-falsifiable.
"""
from __future__ import annotations

import argparse
from array import array
import dataclasses
import math
import pathlib
import struct
import zlib


Vec3 = tuple[float, float, float]
Face = tuple[int, int, int]


@dataclasses.dataclass(frozen=True)
class Mesh:
    name: str
    vertices: tuple[Vec3, ...]
    faces: tuple[Face, ...]


@dataclasses.dataclass(frozen=True)
class View:
    scale: float
    offset_x: float
    offset_y: float


RIGHT = (1.0 / math.sqrt(2.0), 0.0, -1.0 / math.sqrt(2.0))
UP = (-1.0 / math.sqrt(6.0), 2.0 / math.sqrt(6.0), -1.0 / math.sqrt(6.0))
NEAR = (1.0 / math.sqrt(3.0), 1.0 / math.sqrt(3.0), 1.0 / math.sqrt(3.0))
BACKGROUND = bytes((18, 22, 27))


def dot(a: Vec3, b: Vec3) -> float:
    return sum(x * y for x, y in zip(a, b))


def projected(point: Vec3) -> tuple[float, float, float]:
    return dot(point, RIGHT), dot(point, UP), dot(point, NEAR)


def screen(point: Vec3, view: View) -> tuple[float, float, float]:
    x, y, depth = projected(point)
    return x * view.scale + view.offset_x, -y * view.scale + view.offset_y, depth


def fit_view(points: list[Vec3], width: int, height: int, margin: int = 36) -> View:
    if not points or width <= margin * 2 or height <= margin * 2:
        raise ValueError("preview needs geometry and dimensions larger than its margins")
    projected_points = [projected(point) for point in points]
    min_x = min(point[0] for point in projected_points)
    max_x = max(point[0] for point in projected_points)
    min_y = min(point[1] for point in projected_points)
    max_y = max(point[1] for point in projected_points)
    scale = min((width - margin * 2) / max(max_x - min_x, 1e-6),
                (height - margin * 2) / max(max_y - min_y, 1e-6))
    return View(scale, width / 2.0 - (min_x + max_x) * scale / 2.0,
                height / 2.0 + (min_y + max_y) * scale / 2.0)


def clip_polygon_axis(polygon: list[Vec3], axis: int, boundary: float, keep_greater: bool) \
        -> list[Vec3]:
    if not polygon:
        return []

    def inside(point: Vec3) -> bool:
        return point[axis] >= boundary if keep_greater else point[axis] <= boundary

    output = []
    previous = polygon[-1]
    previous_inside = inside(previous)
    for current in polygon:
        current_inside = inside(current)
        if current_inside != previous_inside:
            delta = current[axis] - previous[axis]
            if abs(delta) > 1e-12:
                fraction = (boundary - previous[axis]) / delta
                output.append(tuple(previous[index] + fraction * (current[index] - previous[index])
                                    for index in range(3)))
        if current_inside:
            output.append(current)
        previous, previous_inside = current, current_inside
    return output


def clip_meshes(meshes: list[Mesh], bounds: tuple[float, float, float, float]) -> list[Mesh]:
    """Clip mesh triangles to an X/Z rectangle without assuming filename-cell ownership."""
    x0, z0, x1, z1 = bounds
    result = []
    for mesh in meshes:
        vertices = []
        faces = []
        for face in mesh.faces:
            polygon = [mesh.vertices[index] for index in face]
            for axis, boundary, keep_greater in (
                    (0, x0, True), (0, x1, False), (2, z0, True), (2, z1, False)):
                polygon = clip_polygon_axis(polygon, axis, boundary, keep_greater)
            if len(polygon) < 3:
                continue
            start = len(vertices)
            vertices.extend(polygon)
            faces.extend((start, start + index, start + index + 1)
                         for index in range(1, len(polygon) - 1))
        if faces:
            result.append(Mesh(mesh.name, tuple(vertices), tuple(faces)))
    if not result:
        raise ValueError("selected map window clipped away every mesh")
    return result


def transform_meshes(meshes: list[Mesh], transform) -> list[Mesh]:
    return [Mesh(mesh.name, tuple(transform(point) for point in mesh.vertices), mesh.faces)
            for mesh in meshes]


def cross(a: Vec3, b: Vec3, c: Vec3) -> Vec3:
    ab = tuple(b[index] - a[index] for index in range(3))
    ac = tuple(c[index] - a[index] for index in range(3))
    return (ab[1] * ac[2] - ab[2] * ac[1],
            ab[2] * ac[0] - ab[0] * ac[2],
            ab[0] * ac[1] - ab[1] * ac[0])


def triangle_colour(vertices: tuple[Vec3, Vec3, Vec3], low_y: float, high_y: float) \
        -> tuple[int, int, int]:
    normal = cross(*vertices)
    length = math.sqrt(dot(normal, normal))
    light = (0.35, 0.88, 0.31)
    lambert = abs(dot(normal, light)) / max(length, 1e-9)
    average_y = sum(vertex[1] for vertex in vertices) / 3.0
    elevation = (average_y - low_y) / max(high_y - low_y, 1e-6)
    low = (55, 91, 111)
    high = (220, 184, 105)
    base = tuple(low[index] + (high[index] - low[index]) * elevation for index in range(3))
    shade = 0.48 + 0.52 * lambert
    return tuple(max(0, min(255, round(channel * shade))) for channel in base)


def rasterize(meshes: list[Mesh], width: int, height: int, view: View | None = None) \
        -> tuple[list[bytes], int, View]:
    points = [point for mesh in meshes for point in mesh.vertices]
    if not points:
        raise ValueError("preview received no geometry")
    resolved_view = view or fit_view(points, width, height)
    low_y = min(point[1] for point in points)
    high_y = max(point[1] for point in points)
    pixels = bytearray(BACKGROUND * (width * height))
    depth = array("f", [-math.inf]) * (width * height)
    drawn = 0
    for mesh in meshes:
        for face in mesh.faces:
            world = tuple(mesh.vertices[index] for index in face)
            tri = tuple(screen(point, resolved_view) for point in world)
            min_x = max(0, math.floor(min(point[0] for point in tri)))
            max_x = min(width - 1, math.ceil(max(point[0] for point in tri)))
            min_y = max(0, math.floor(min(point[1] for point in tri)))
            max_y = min(height - 1, math.ceil(max(point[1] for point in tri)))
            ax, ay, _ = tri[0]
            bx, by, _ = tri[1]
            cx, cy, _ = tri[2]
            denominator = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(denominator) < 1e-9:
                continue
            colour = triangle_colour(world, low_y, high_y)
            touched = False
            for py in range(min_y, max_y + 1):
                for px in range(min_x, max_x + 1):
                    sample_x, sample_y = px + 0.5, py + 0.5
                    wa = ((by - cy) * (sample_x - cx) + (cx - bx) * (sample_y - cy)) / denominator
                    wb = ((cy - ay) * (sample_x - cx) + (ax - cx) * (sample_y - cy)) / denominator
                    wc = 1.0 - wa - wb
                    if wa < -1e-6 or wb < -1e-6 or wc < -1e-6:
                        continue
                    candidate = wa * tri[0][2] + wb * tri[1][2] + wc * tri[2][2]
                    index = py * width + px
                    if candidate <= depth[index]:
                        continue
                    depth[index] = candidate
                    offset = index * 3
                    pixels[offset:offset + 3] = bytes(colour)
                    touched = True
            drawn += int(touched)
    rows = [bytes(pixels[y * width * 3:(y + 1) * width * 3]) for y in range(height)]
    return rows, drawn, resolved_view


def write_png(path: pathlib.Path, rows: list[bytes], width: int, height: int) -> None:
    raw = b"".join(b"\0" + row for row in rows)

    def chunk(kind: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(kind + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", crc)

    path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                     chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def write_obj(path: pathlib.Path, meshes: list[Mesh]) -> None:
    lines = ["# PRIVATE GENERATED VIEW — user-supplied geometry; do not commit."]
    base = 1
    for mesh in meshes:
        lines.extend((f"o {mesh.name}", *(f"v {x:g} {y:g} {z:g}" for x, y, z in mesh.vertices)))
        lines.extend(f"f {a + base} {b + base} {c + base}" for a, b, c in mesh.faces)
        base += len(mesh.vertices)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def selftest() -> None:
    cube = Mesh("cube", ((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)), ((0, 1, 2),))
    view = fit_view(list(cube.vertices), 128, 96, 12)
    first, first_drawn, first_view = rasterize([cube], 128, 96, view)
    second, second_drawn, second_view = rasterize([cube], 128, 96, view)
    shifted = transform_meshes([cube], lambda point: (point[0], point[1], point[2] + 1.0))
    changed, changed_drawn, _ = rasterize(shifted, 128, 96, view)
    assert first == second and first_drawn == second_drawn == changed_drawn == 1
    assert first_view is view and second_view is view and first != changed
    clipped = clip_meshes([Mesh("extra-row", ((0.0, 0.0, 127.0), (1.0, 0.0, 129.0),
                                               (2.0, 0.0, 127.0)), ((0, 1, 2),))],
                          (0.0, 0.0, 160.0, 128.0))
    assert all(point[2] <= 128.0 for point in clipped[0].vertices)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true", required=True)
    parser.parse_args()
    selftest()
    print("selftest: a shared View made identical geometry byte-identical, a one-cell displacement "
          "differed, and clipping removed an extra map row (4/4 checks passed)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
