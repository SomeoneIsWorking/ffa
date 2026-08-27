#!/usr/bin/env python3
"""Import exact AoM map triangles into the native remake's private world cache.

The source archive is user-supplied and the output belongs under ``data/generated``.  Every AoM
room-state is clipped to the map cell that activates it before its coordinates are normalized to
FFA metatile units.  No terrain closure, heightfield, support column, or inferred wall is created.
"""
from __future__ import annotations

import argparse
import dataclasses
import hashlib
import pathlib
import re
import struct

from aom_vita_geometry import extract_collision_rooms, extract_visual_meshes
from geometry_preview import clip_meshes, clip_polygon_axis
from terrain_topology import AOM_UNITS_PER_CELL, Triangle


MAGIC = b"FFAAOM3D"
VERSION = 1
ROOM_WIDTH = 10.0
ROOM_DEPTH = 8.0
HEADER = struct.Struct("<8s7I32s")
ROOM_RECORD = struct.Struct("<4H4I")
VISUAL_TRIANGLE = struct.Struct("<9f")
COLLISION_TRIANGLE = struct.Struct("<9fI")
ROOM_NAME = re.compile(r"M(?P<map>\d{4})_(?P<x>\d{2})_(?P<y>\d{2})")


@dataclasses.dataclass(frozen=True)
class CacheRoom:
    x: int
    y: int
    visual: tuple[tuple[tuple[float, float, float], ...], ...]
    collision: tuple[Triangle, ...]


@dataclasses.dataclass(frozen=True)
class WorldCache:
    map_index: int
    width: int
    height: int
    source_sha256: bytes
    rooms: tuple[CacheRoom, ...]


def _room_coordinate(name: str, map_index: int) -> tuple[int, int]:
    match = ROOM_NAME.fullmatch(name)
    if match is None or int(match.group("map")) != map_index:
        raise ValueError(f"unexpected room name for M{map_index:04d}: {name}")
    return int(match.group("x")), int(match.group("y"))


def _clip_triangle(triangle: Triangle, bounds: tuple[float, float, float, float]) \
        -> list[Triangle]:
    x0, z0, x1, z1 = bounds
    polygon = [triangle.a, triangle.b, triangle.c]
    for axis, boundary, keep_greater in (
            (0, x0, True), (0, x1, False), (2, z0, True), (2, z1, False)):
        polygon = clip_polygon_axis(polygon, axis, boundary, keep_greater)
    if len(polygon) < 3:
        return []
    return [Triangle(polygon[0], polygon[index], polygon[index + 1], triangle.mask)
            for index in range(1, len(polygon) - 1)]


def _normalize(point: tuple[float, float, float]) -> tuple[float, float, float]:
    return tuple(value / AOM_UNITS_PER_CELL for value in point)


def build_cache(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int) -> WorldCache:
    visual_meshes, visual_entries, visual_grid = extract_visual_meshes(archive, aom_repo, map_index)
    collision_rooms, collision_entries, collision_grid = extract_collision_rooms(
        archive, aom_repo, map_index)
    if visual_grid != collision_grid:
        raise ValueError(f"visual grid {visual_grid} != collision grid {collision_grid}")

    width, height = visual_grid
    visual_by_room = {}
    for mesh in visual_meshes:
        coordinate = _room_coordinate(mesh.name, map_index)
        if coordinate in visual_by_room:
            raise ValueError(f"duplicate visual room {mesh.name}")
        visual_by_room[coordinate] = mesh
    collision_by_room = {
        _room_coordinate(name, map_index): triangles for name, triangles in collision_rooms.items()
    }

    expected = {(x, y) for y in range(height) for x in range(width)}
    for label, actual in (("visual", set(visual_by_room)), ("collision", set(collision_by_room))):
        if actual != expected:
            missing = min(expected - actual) if expected - actual else None
            raise ValueError(f"{label} covered {len(actual)}/{len(expected)} rooms; first missing: {missing}")

    rooms = []
    for y in range(height):
        for x in range(width):
            coordinate = (x, y)
            bounds = (x * ROOM_WIDTH * AOM_UNITS_PER_CELL,
                      y * ROOM_DEPTH * AOM_UNITS_PER_CELL,
                      (x + 1) * ROOM_WIDTH * AOM_UNITS_PER_CELL,
                      (y + 1) * ROOM_DEPTH * AOM_UNITS_PER_CELL)
            clipped_visual = clip_meshes([visual_by_room[coordinate]], bounds)
            visual = tuple(tuple(_normalize(clipped_visual[0].vertices[index]) for index in face)
                           for face in clipped_visual[0].faces)
            clipped_collision = []
            for triangle in collision_by_room[coordinate]:
                clipped_collision.extend(_clip_triangle(triangle, bounds))
            if not visual or not clipped_collision:
                raise ValueError(f"M{map_index:04d}_{x:02d}_{y:02d} clipped to empty geometry")
            collision = tuple(Triangle(_normalize(triangle.a), _normalize(triangle.b),
                                       _normalize(triangle.c), triangle.mask)
                              for triangle in clipped_collision)
            rooms.append(CacheRoom(x, y, visual, collision))

    with archive.open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").digest()
    print(f"source archive: {visual_entries} entries; M{map_index:04d}: {width}x{height} rooms; "
          f"visual/collision matched {len(rooms)}/{width * height}")
    if collision_entries != visual_entries:
        raise ValueError(f"archive denominator changed between passes: {visual_entries} != {collision_entries}")
    return WorldCache(map_index, width, height, digest, tuple(rooms))


def encode_cache(cache: WorldCache) -> bytes:
    if len(cache.source_sha256) != 32:
        raise ValueError("source SHA-256 must contain 32 bytes")
    if len(cache.rooms) != cache.width * cache.height:
        raise ValueError("cache must contain one room for every grid coordinate")
    visual_count = sum(len(room.visual) for room in cache.rooms)
    collision_count = sum(len(room.collision) for room in cache.rooms)
    data = bytearray(HEADER.pack(MAGIC, VERSION, cache.map_index, cache.width, cache.height,
                                 len(cache.rooms), visual_count, collision_count,
                                 cache.source_sha256))
    visual_first = collision_first = 0
    for room in cache.rooms:
        data.extend(ROOM_RECORD.pack(room.x, room.y, 0, 0, visual_first, len(room.visual),
                                     collision_first, len(room.collision)))
        visual_first += len(room.visual)
        collision_first += len(room.collision)
    for room in cache.rooms:
        for triangle in room.visual:
            data.extend(VISUAL_TRIANGLE.pack(*(value for point in triangle for value in point)))
    for room in cache.rooms:
        for triangle in room.collision:
            data.extend(COLLISION_TRIANGLE.pack(*triangle.a, *triangle.b, *triangle.c, triangle.mask))
    return bytes(data)


def decode_cache(data: bytes) -> WorldCache:
    """Decode and validate the complete portable cache."""
    if len(data) < HEADER.size:
        raise ValueError("cache is shorter than its header")
    magic, version, map_index, width, height, room_count, visual_count, collision_count, digest = \
        HEADER.unpack_from(data)
    if magic != MAGIC or version != VERSION:
        raise ValueError("cache magic or version is unsupported")
    if room_count != width * height:
        raise ValueError("cache room count does not cover its grid")
    expected_size = (HEADER.size + room_count * ROOM_RECORD.size +
                     visual_count * VISUAL_TRIANGLE.size + collision_count * COLLISION_TRIANGLE.size)
    if len(data) != expected_size:
        raise ValueError(f"cache size {len(data)} != declared size {expected_size}")
    seen = set()
    expected_visual_first = expected_collision_first = 0
    records = []
    for index in range(room_count):
        x, y, reserved0, reserved1, visual_first, room_visual_count, collision_first, \
            room_collision_count = ROOM_RECORD.unpack_from(data, HEADER.size + index * ROOM_RECORD.size)
        if reserved0 or reserved1 or x >= width or y >= height or (x, y) in seen:
            raise ValueError("cache room table is invalid")
        if visual_first != expected_visual_first or collision_first != expected_collision_first:
            raise ValueError("cache room triangle spans are not contiguous")
        seen.add((x, y))
        records.append((x, y, visual_first, room_visual_count,
                        collision_first, room_collision_count))
        expected_visual_first += room_visual_count
        expected_collision_first += room_collision_count
    if expected_visual_first != visual_count or expected_collision_first != collision_count:
        raise ValueError("cache room spans do not cover the declared triangles")

    visual_offset = HEADER.size + room_count * ROOM_RECORD.size
    collision_offset = visual_offset + visual_count * VISUAL_TRIANGLE.size
    visual_triangles = []
    for index in range(visual_count):
        values = VISUAL_TRIANGLE.unpack_from(data, visual_offset + index * VISUAL_TRIANGLE.size)
        visual_triangles.append(tuple(tuple(values[point * 3:point * 3 + 3]) for point in range(3)))
    collision_triangles = []
    for index in range(collision_count):
        values = COLLISION_TRIANGLE.unpack_from(
            data, collision_offset + index * COLLISION_TRIANGLE.size)
        collision_triangles.append(Triangle(tuple(values[0:3]), tuple(values[3:6]),
                                            tuple(values[6:9]), values[9]))
    rooms = tuple(CacheRoom(x, y,
                            tuple(visual_triangles[visual_first:visual_first + room_visual_count]),
                            tuple(collision_triangles[
                                collision_first:collision_first + room_collision_count]))
                  for x, y, visual_first, room_visual_count, collision_first, room_collision_count
                  in records)
    return WorldCache(map_index, width, height, digest, rooms)


def inspect_cache(data: bytes) -> tuple[int, int, int, int, int]:
    """Validate the cache and return its map/grid/triangle denominator."""
    cache = decode_cache(data)
    return (cache.map_index, cache.width, cache.height,
            sum(len(room.visual) for room in cache.rooms),
            sum(len(room.collision) for room in cache.rooms))


def selftest() -> None:
    visual = (((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0)),)
    collision = (Triangle(*visual[0], 7),)
    cache = WorldCache(0, 1, 1, bytes(range(32)), (CacheRoom(0, 0, visual, collision),))
    encoded = encode_cache(cache)
    assert inspect_cache(encoded) == (0, 1, 1, 1, 1)
    assert decode_cache(encoded) == cache
    for bad in (encoded[:-1], b"bad", encoded[:8] + struct.pack("<I", 99) + encoded[12:]):
        try:
            inspect_cache(bad)
        except ValueError:
            pass
        else:
            raise AssertionError("invalid cache passed validation")
    clipped = _clip_triangle(Triangle((-1.0, 2.0, 0.0), (1.0, 2.0, 0.0),
                                      (0.0, 2.0, 1.0), 5), (0.0, 0.0, 1.0, 1.0))
    assert clipped and all(point[0] >= 0.0 for triangle in clipped
                           for point in (triangle.a, triangle.b, triangle.c))
    print("import_aom_world selftest: positive cache and clipping passed; "
          "truncation, magic, and version negatives rejected")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=pathlib.Path)
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="checkout containing the evidenced MPK/SMDL decoders")
    parser.add_argument("--map-index", type=int, default=0)
    parser.add_argument("--output", type=pathlib.Path)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        return 0
    if args.archive is None or args.aom_repo is None or args.output is None:
        parser.error("--archive, --aom-repo, and --output are required unless --selftest is used")
    cache = build_cache(args.archive, args.aom_repo, args.map_index)
    encoded = encode_cache(cache)
    inspect_cache(encoded)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(encoded)
    visual_count = sum(len(room.visual) for room in cache.rooms)
    collision_count = sum(len(room.collision) for room in cache.rooms)
    print(f"wrote {args.output}: {len(cache.rooms)} rooms, {visual_count} visual triangles, "
          f"{collision_count} collision triangles, {len(encoded)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
