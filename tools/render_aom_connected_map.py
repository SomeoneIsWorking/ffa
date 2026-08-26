#!/usr/bin/env python3
"""Build and preview a connected AoM/Vita room neighborhood in authored world coordinates.

The room meshes already contain their map-space positions.  This tool deliberately does not add
the filename's room origin a second time.  Outputs contain user-supplied game geometry and therefore
belong under the gitignored ``scratch/`` tree.
"""
from __future__ import annotations

import argparse
import dataclasses
import importlib.util
import math
import os
import pathlib
import struct
import sys
import zlib


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
AOM_ROOM_WIDTH = 300.0
AOM_ROOM_DEPTH = 240.0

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


def load_module(name: str, path: pathlib.Path):
    if not path.is_file():
        raise ValueError(f"required AoM parser does not exist: {path}")
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ValueError(f"cannot import AoM parser: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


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


def extract_meshes(archive: pathlib.Path, aom_repo: pathlib.Path, names: list[str]) \
        -> tuple[list[Mesh], int]:
    asset_tools = aom_repo / "tools" / "asset"
    mpk = load_module("aom_vita_mpk", asset_tools / "mpk.py")
    smdl = load_module("aom_vita_smdl", asset_tools / "smdl.py")
    expected = {f"sk1/{name}.smdl" for name in names}
    meshes = []
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches = {entry[0]: entry for entry in entries if entry[0] in expected}
        missing = sorted(expected - matches.keys())
        if missing:
            raise ValueError(
                f"scanned {entry_count} Vita archive entries; matched {len(matches)}/{len(expected)} "
                f"visual room meshes; first missing: {missing[0]}"
            )
        for name in names:
            path = f"sk1/{name}.smdl"
            _, _, offset, compressed, unpacked = matches[path]
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            model = smdl.parse(data)
            vertices = tuple(tuple(float(value) for value in point)
                             for point in smdl.positions(data, model))
            indices = smdl.indices(data, model)
            if not vertices or not indices or len(indices) % 3:
                raise ValueError(f"{path}: empty or non-triangular visual mesh")
            faces = tuple(tuple(indices[index:index + 3]) for index in range(0, len(indices), 3))
            meshes.append(Mesh(name, vertices, faces))
    return meshes, entry_count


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
    """Clip rather than translate multi-cell room meshes to the requested connected map window."""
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
        raise ValueError("selected map window clipped away every visual mesh")
    return result


def dot(a: Vec3, b: Vec3) -> float:
    return sum(x * y for x, y in zip(a, b))


RIGHT = (1.0 / math.sqrt(2.0), 0.0, -1.0 / math.sqrt(2.0))
UP = (-1.0 / math.sqrt(6.0), 2.0 / math.sqrt(6.0), -1.0 / math.sqrt(6.0))
NEAR = (1.0 / math.sqrt(3.0), 1.0 / math.sqrt(3.0), 1.0 / math.sqrt(3.0))


def projected(point: Vec3) -> tuple[float, float, float]:
    return dot(point, RIGHT), dot(point, UP), dot(point, NEAR)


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


def screen(point: Vec3, view: View) -> tuple[float, float, float]:
    x, y, depth = projected(point)
    return x * view.scale + view.offset_x, -y * view.scale + view.offset_y, depth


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


def rasterize(meshes: list[Mesh], width: int, height: int) -> tuple[list[bytes], int, View]:
    points = [point for mesh in meshes for point in mesh.vertices]
    view = fit_view(points, width, height)
    low_y = min(point[1] for point in points)
    high_y = max(point[1] for point in points)
    pixels = bytearray((18, 22, 27) * (width * height))
    depth = [-math.inf] * (width * height)
    drawn = 0
    for mesh in meshes:
        for face in mesh.faces:
            world = tuple(mesh.vertices[index] for index in face)
            tri = tuple(screen(point, view) for point in world)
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
    return rows, drawn, view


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
    lines = ["# PRIVATE GENERATED VIEW — user-supplied AoM/Vita geometry; do not commit."]
    base = 1
    for mesh in meshes:
        lines.extend((f"o {mesh.name}", *(f"v {x:g} {y:g} {z:g}" for x, y, z in mesh.vertices)))
        lines.extend(f"f {a + base} {b + base} {c + base}" for a, b, c in mesh.faces)
        base += len(mesh.vertices)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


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
              "a 3x3 name grid kept its center, and crop clipping retained no outside vertex "
              "(4/4 checks passed)")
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
        names = room_names(args.map, args.center, args.radius)
        raw_meshes, entry_count = extract_meshes(archive, aom_repo, names)
        cx, cy = args.center
        crop_bounds = ((cx - args.radius) * AOM_ROOM_WIDTH,
                       (cy - args.radius) * AOM_ROOM_DEPTH,
                       (cx + args.radius + 1) * AOM_ROOM_WIDTH,
                       (cy + args.radius + 1) * AOM_ROOM_DEPTH)
        meshes = clip_meshes(raw_meshes, crop_bounds)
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
    print(f"Vita archive: {entry_count} entries scanned, {len(meshes)}/{len(names)} visual meshes decoded")
    print(f"connected geometry: {raw_faces} source triangles clipped to {faces}, {vertices} clipped "
          f"vertices, {drawn}/{faces} non-degenerate triangles reached the preview")
    print(f"authored bounds: x {min(xs):g}..{max(xs):g}, y {min(ys):g}..{max(ys):g}, "
          f"z {min(zs):g}..{max(zs):g}; no per-room translation applied")
    print(f"wrote {args.out} and private connected mesh {args.obj_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
