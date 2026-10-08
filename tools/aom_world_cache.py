"""Decode the private AoM `.aomworld` cache and sample its floors on an FFA-cell lattice.

The one Python reader of the cache. It decodes exactly as `src/world/aom_world_geometry.cpp` does,
including its refusals, and samples room-owned collision floors and visual surfaces at a caller-
chosen number of samples per FFA cell. `tools/measure_plateau_heights.py` (quarter cells, the
calibration rate of `00.plateau-heights`) and `tools/aom_room_reference.py` (the 1/16 world lattice)
both read through it. Offline maintainer use only: the product never reads AoM data.
"""

from __future__ import annotations

import collections
import math
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_CACHE = ROOT / "data/generated/aom/M0000.aomworld"

ROOM_CELLS_W, ROOM_CELLS_H = 10, 8
MAP_ROOMS_W, MAP_ROOMS_H = 16, 16
MAP_CELLS_W, MAP_CELLS_H = MAP_ROOMS_W * ROOM_CELLS_W, MAP_ROOMS_H * ROOM_CELLS_H
# The one evidenced registration is FFA map $00 against M0000; AoM's appended y=16 row is outside
# the canonical FFA crop and is skipped rather than mapped onto nothing.
AOM_MAP_INDEX, AOM_GRID = 0, (16, 17)
# AoM's documented GetFloor mask.
FLOOR_MASK = 0x7

CACHE_MAGIC, CACHE_VERSION = b"FFAAOM3D", 1
CACHE_HEADER = struct.Struct("<8s7I32s")
CACHE_ROOM = struct.Struct("<4H4I")
CACHE_VISUAL_TRIANGLE = struct.Struct("<9f")
CACHE_COLLISION_TRIANGLE = struct.Struct("<9fI")


class CacheError(ValueError):
    """A reason the file is not the private cache it claims to be."""


class CacheRoom:
    """One room state, already clipped to its own cell and normalized to FFA cells."""

    __slots__ = ("x", "y", "visual", "collision")

    def __init__(self, x: int, y: int, visual: list, collision: list) -> None:
        self.x, self.y = x, y
        self.visual, self.collision = visual, collision


def read_cache(path: pathlib.Path) -> tuple[int, int, int, str, list[CacheRoom]]:
    """Decode the private cache exactly as `AomWorldGeometry::load` does, including its refusals."""
    data = path.read_bytes()
    if len(data) < CACHE_HEADER.size:
        raise CacheError(f"{path.name} is shorter than its header")
    magic, version, map_index, width, height, rooms, visuals, collisions, digest = \
        CACHE_HEADER.unpack_from(data)
    if magic != CACHE_MAGIC or version != CACHE_VERSION:
        raise CacheError(f"{path.name} magic or version is unsupported")
    if rooms != width * height:
        raise CacheError(f"{path.name} holds {rooms} rooms, not {width}x{height}")
    declared = (CACHE_HEADER.size + rooms * CACHE_ROOM.size +
                visuals * CACHE_VISUAL_TRIANGLE.size + collisions * CACHE_COLLISION_TRIANGLE.size)
    if len(data) != declared:
        raise CacheError(f"{path.name} is {len(data)} bytes, declared {declared}")
    records, seen = [], set()
    visual_first = collision_first = 0
    for index in range(rooms):
        x, y, spare0, spare1, v_first, v_count, c_first, c_count = \
            CACHE_ROOM.unpack_from(data, CACHE_HEADER.size + index * CACHE_ROOM.size)
        if spare0 or spare1 or x >= width or y >= height or (x, y) in seen:
            raise CacheError(f"{path.name} room table is invalid at record {index}")
        if v_first != visual_first or c_first != collision_first:
            raise CacheError(f"{path.name} room triangle spans are not contiguous")
        seen.add((x, y))
        records.append((x, y, v_first, v_count, c_first, c_count))
        visual_first += v_count
        collision_first += c_count
    if visual_first != visuals or collision_first != collisions:
        raise CacheError(f"{path.name} room spans do not cover its triangle arrays")
    visual_offset = CACHE_HEADER.size + rooms * CACHE_ROOM.size
    collision_offset = visual_offset + visuals * CACHE_VISUAL_TRIANGLE.size
    visual = [CACHE_VISUAL_TRIANGLE.unpack_from(data, visual_offset + index * 36)
              for index in range(visuals)]
    collision = [CACHE_COLLISION_TRIANGLE.unpack_from(data, collision_offset + index * 40)
                 for index in range(collisions)]
    return map_index, width, height, digest.hex(), [
        CacheRoom(x, y, visual[v_first:v_first + v_count], collision[c_first:c_first + c_count])
        for x, y, v_first, v_count, c_first, c_count in records]


def read_registered_cache(path: pathlib.Path) -> tuple[str, list[CacheRoom]]:
    """`read_cache`, refusing any cache other than the evidenced map-$00/M0000 registration."""
    map_index, width, height, digest, rooms = read_cache(path)
    if (map_index, width, height) != (AOM_MAP_INDEX,) + AOM_GRID:
        raise CacheError(f"{path.name} is M{map_index:04d} {width}x{height}; the evidenced "
                         f"registration is FFA map $00 against M0000 16x17")
    return digest, rooms


def cross_xz(a, b, x: float, z: float) -> float:
    return (b[0] - a[0]) * (z - a[2]) - (b[2] - a[2]) * (x - a[0])


def inside_xz(a, b, c, x: float, z: float) -> bool:
    ab, bc, ca = cross_xz(a, b, x, z), cross_xz(b, c, x, z), cross_xz(c, a, x, z)
    epsilon = 1e-5
    return (min(ab, bc, ca) >= -epsilon) or (max(ab, bc, ca) <= epsilon)


def edge(a, b, p) -> float:
    """Twice the signed area of triangle (a, b, p); the standard rasterizer edge function."""
    return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])


def floor_samples(rooms: list[CacheRoom], per_cell: int):
    """Every floor-mask collision sample at `per_cell` samples per FFA cell.

    Yields (x, world_z, height, mask, normal_y, inside_room) in lattice sample units, with the
    interpolated height in cells and the triangle's unit normal Y (1 flat, 0 vertical).
    """
    step = 1.0 / per_cell
    map_w, map_h = MAP_CELLS_W * per_cell, MAP_CELLS_H * per_cell
    for room in rooms:
        if room.x >= MAP_ROOMS_W or room.y >= MAP_ROOMS_H:
            continue  # AoM's appended y=16 row sits outside the canonical FFA crop
        x_lo = room.x * ROOM_CELLS_W * per_cell
        x_hi = x_lo + ROOM_CELLS_W * per_cell
        z_lo = room.y * ROOM_CELLS_H * per_cell
        z_hi = z_lo + ROOM_CELLS_H * per_cell
        for triangle in room.collision:
            if not triangle[9] & FLOOR_MASK:
                continue
            a, b, c = triangle[0:3], triangle[3:6], triangle[6:9]
            denominator = (b[0] - a[0]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[0] - a[0])
            if abs(denominator) <= 1e-4:
                continue
            normal_y = normal_up(a, b, c)
            for z in range(max(0, math.floor(min(a[2], b[2], c[2]) / step)),
                           min(map_h, math.ceil(max(a[2], b[2], c[2]) / step))):
                for x in range(max(0, math.floor(min(a[0], b[0], c[0]) / step)),
                               min(map_w, math.ceil(max(a[0], b[0], c[0]) / step))):
                    sample_x, sample_z = (x + 0.5) * step, (z + 0.5) * step
                    if not inside_xz(a, b, c, sample_x, sample_z):
                        continue
                    wa = cross_xz(b, c, sample_x, sample_z) / denominator
                    wb = cross_xz(c, a, sample_x, sample_z) / denominator
                    height = wa * a[1] + wb * b[1] + (1.0 - wa - wb) * c[1]
                    # The cache is already clipped per room, so an outside sample would be a
                    # decoder defect rather than the cross-room leak the archive path had to reject.
                    yield x, z, height, triangle[9], normal_y, x_lo <= x < x_hi and z_lo <= z < z_hi


def normal_up(a, b, c) -> float:
    """|unit normal . Y| of a triangle: 1 for a flat floor, 0 for a vertical wall."""
    u = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    v = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    length = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
    return abs(n[1]) / length if length else 0.0


def rasterize_floors(rooms: list[CacheRoom], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Sample every room's floor-mask collision at `per_cell` samples per FFA cell.

    Returns {level: {(x, world_z)}} in lattice units, where level is the interpolated height
    rounded to the same lattice, plus the retained and out-of-room sample counts.
    """
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    retained = rejected = 0
    for x, z, height, _, _, inside_room in floor_samples(rooms, per_cell):
        if not inside_room:
            rejected += 1
            continue
        occupied[round(height * per_cell)].add((x, z))
        retained += 1
    return dict(occupied), retained, rejected


class TopFloor:
    """The highest floor-mask surface over one lattice sample, and the floors under it."""

    __slots__ = ("height", "mask", "normal_y", "below")

    def __init__(self, height: float, mask: int, normal_y: float) -> None:
        self.height, self.mask, self.normal_y = height, mask, normal_y
        self.below: list[tuple[float, int, float]] = []


def top_floors(rooms: list[CacheRoom], per_cell: int) -> dict[tuple[int, int], TopFloor]:
    """{(x, world_z): TopFloor} for every sample some room-owned floor covers (world frame)."""
    stacks: dict[tuple[int, int], list[tuple[float, int, float]]] = collections.defaultdict(list)
    for x, z, height, mask, normal_y, inside_room in floor_samples(rooms, per_cell):
        if inside_room:
            stacks[(x, z)].append((height, mask, normal_y))
    result = {}
    for sample, stack in stacks.items():
        stack.sort(key=lambda entry: -entry[0])
        top = TopFloor(*stack[0])
        top.below = stack[1:]
        result[sample] = top
    return result


def steep_triangles(rooms: list[CacheRoom], mask: int, max_normal_y: float = 0.7071):
    """((room_x, room_y), triangle) for each collision triangle of `mask` steeper than 45 degrees,
    the class AoM's X/Z primitive treats as blocking (AomWorldGeometry::blocked_xz)."""
    for room in rooms:
        if room.y >= MAP_ROOMS_H:
            continue
        for triangle in room.collision:
            if triangle[9] & mask and normal_up(triangle[0:3], triangle[3:6], triangle[6:9]) < max_normal_y:
                yield (room.x, room.y), triangle


def visible_source_floors(occupied: dict[int, set[tuple[int, int]]], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Inverse-project world floors into FFA's source picture on the same lattice.

    `source_z = world_z - level`. Interiors and hidden layers put several floors on one source
    pixel; the highest is the only one an orthographic camera can see there.
    """
    map_w, map_h = MAP_CELLS_W * per_cell, MAP_CELLS_H * per_cell
    visible: dict[tuple[int, int], int] = {}
    clipped = occluded = 0
    for level, cells in occupied.items():
        for x, world_z in cells:
            source_z = world_z - level
            if not (0 <= x < map_w and 0 <= source_z < map_h):
                clipped += 1
                continue
            previous = visible.get((x, source_z))
            if previous is None or level > previous:
                visible[(x, source_z)] = level
            occluded += 1 if previous is not None else 0
    projected: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for cell, level in visible.items():
        projected[level].add(cell)
    return dict(projected), clipped, occluded


def visual_source_heights(rooms: list[CacheRoom], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int]:
    """Exact visual fallback for source pixels no room-owned collision floor reaches.

    Rasterizes AoM's visual triangles under FFA's `source_z = world_z - height` projection with a
    depth test, keeping the nearest surface's height at each source sample.
    """
    map_w, map_h = MAP_CELLS_W * per_cell, MAP_CELLS_H * per_cell
    depth = [-math.inf] * (map_w * map_h)
    sampled: list[float | None] = [None] * (map_w * map_h)
    faces = 0
    for room in rooms:
        if room.y >= MAP_ROOMS_H:
            continue
        for triangle in room.visual:
            a, b, c = triangle[0:3], triangle[3:6], triangle[6:9]
            # (x, z - y, z + y) is FFA's source-picture projection; a sample is a lattice centre.
            screen = tuple((p[0] * per_cell, (p[2] - p[1]) * per_cell, (p[2] + p[1]) * per_cell)
                           for p in (a, b, c))
            denominator = edge(screen[0], screen[1], screen[2])
            if abs(denominator) < 1e-9:
                continue
            touched = False
            for py in range(max(0, math.floor(min(p[1] for p in screen))),
                            min(map_h - 1, math.ceil(max(p[1] for p in screen))) + 1):
                for px in range(max(0, math.floor(min(p[0] for p in screen))),
                                min(map_w - 1, math.ceil(max(p[0] for p in screen))) + 1):
                    sample_x, sample_y = px + 0.5, py + 0.5
                    wa = edge(screen[1], screen[2], (sample_x, sample_y)) / denominator
                    wb = edge(screen[2], screen[0], (sample_x, sample_y)) / denominator
                    wc = 1.0 - wa - wb
                    if min(wa, wb, wc) < -1e-6:
                        continue
                    at = py * map_w + px
                    if wa * screen[0][2] + wb * screen[1][2] + wc * screen[2][2] <= depth[at]:
                        continue
                    depth[at] = wa * screen[0][2] + wb * screen[1][2] + wc * screen[2][2]
                    sampled[at] = wa * a[1] + wb * b[1] + wc * c[1]
                    touched = True
            faces += int(touched)
    projected: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for index, value in enumerate(sampled):
        if value is not None and not math.isnan(value):
            projected[round(value * per_cell)].add((index % map_w, index // map_w))
    return dict(projected), faces
