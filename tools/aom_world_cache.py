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
CACHE_DIR = ROOT / "data/generated/aom"

ROOM_CELLS_W, ROOM_CELLS_H = 10, 8
# AoM's documented GetFloor mask.
FLOOR_MASK = 0x7

CACHE_MAGIC, CACHE_VERSION = b"FFAAOM3D", 1
CACHE_HEADER = struct.Struct("<8s7I32s")
CACHE_ROOM = struct.Struct("<4H4I")
CACHE_VISUAL_TRIANGLE = struct.Struct("<9f")
CACHE_COLLISION_TRIANGLE = struct.Struct("<9fI")


class CacheError(ValueError):
    """A reason the file is not the private cache it claims to be."""


class RoomSource:
    """The AoM window one FFA room is drafted from: AoM map, AoM room and the room-local AoM cell
    that FFA cell (0, 0) lies on. One AoM room may feed several FFA rooms (a 20x8 arena, two
    windows) and an offset row aligns rooms whose door boxes sit on other rows than FFA's."""

    __slots__ = ("aom_map", "room", "offset")

    def __init__(self, aom_map: int, room: tuple[int, int], offset: tuple[int, int] = (0, 0)) -> None:
        self.aom_map, self.room, self.offset = aom_map, tuple(room), tuple(offset)

    def key(self) -> tuple:
        return self.aom_map, self.room, self.offset

    def label(self) -> str:
        return (f"M{self.aom_map:04d} ({self.room[0]},{self.room[1]})"
                + (f" +({self.offset[0]},{self.offset[1]})" if self.offset != (0, 0) else ""))


class Registration:
    """Which AoM window models each FFA room of one FFA map.

    `rooms` maps an FFA room (x, y) to its RoomSource. The cache stores each AoM room in its own
    room-local frame with the local origin at cell (x*10, y*8) (tools/aom_world_import.py), so a
    registered window is moved onto its FFA room and clipped to the FFA room's 10x8 cells. AoM
    rooms no FFA room names are not read.
    """

    __slots__ = ("ffa_map", "rooms", "evidence")

    def __init__(self, ffa_map: int, rooms: dict, evidence: str) -> None:
        self.ffa_map, self.evidence = ffa_map, evidence
        self.rooms = {tuple(ffa): source for ffa, source in rooms.items()}
        keys = [source.key() for source in self.rooms.values()]
        if len(set(keys)) != len(keys):
            raise CacheError(f"FFA map ${ffa_map:02x} registers one AoM window for two FFA rooms")

    @property
    def grid(self) -> tuple[int, int]:
        """The room extent the registered FFA rooms span, (width, height)."""
        return max(x for x, _ in self.rooms) + 1, max(y for _, y in self.rooms) + 1

    @property
    def aom_maps(self) -> list[int]:
        return sorted({source.aom_map for source in self.rooms.values()})

    def cache_path(self, aom_map: int) -> pathlib.Path:
        return CACHE_DIR / f"M{aom_map:04d}.aomworld"

    def label(self) -> str:
        return "+".join(f"M{aom_map:04d}" for aom_map in self.aom_maps)


def identity(aom_map: int, rooms) -> dict:
    return {room: RoomSource(aom_map, room) for room in rooms}


def sources(aom_map: int, rooms: dict) -> dict:
    return {ffa: RoomSource(aom_map, aom) for ffa, aom in rooms.items()}


REGISTRATIONS = {
    0x00: Registration(0x00, identity(0, ((x, y) for y in range(16) for x in range(16))),
                       "M0000 is the overworld; its appended y=16 row is outside FFA's 16x16 grid"),
    # Topple: every FFA touch trigger of 0E (0,0) (1,0) (0,1) sits on an AoM EvBoxOne cell of the
    # same M0002 room; M0002 (3..7,0) are house interiors FFA keeps in maps $02/$03/$04. The other
    # windows are the census's proven rows (docs/aom-correspondence.md).
    0x0E: Registration(0x0E, {
        **identity(2, ((0, 0), (1, 0), (0, 1), (1, 1))),
        (1, 2): RoomSource(24, (6, 0)),
        (6, 2): RoomSource(16, (4, 1), (0, 1)),
        **sources(6, {(0, 3): (0, 0), (1, 3): (1, 0), (0, 4): (0, 1), (1, 4): (1, 1),
                      (0, 5): (0, 2), (1, 5): (1, 2)}),
        **sources(5, {(5, 3): (0, 0), (6, 3): (1, 0)}),
        (4, 4): RoomSource(22, (5, 4), (0, 2)),
        (5, 4): RoomSource(22, (6, 4), (0, 2)),
        (3, 5): RoomSource(25, (0, 1), (0, 4)),
        (4, 5): RoomSource(22, (7, 12), (1, -1)),
        (5, 5): RoomSource(22, (8, 12), (-1, -1)),
        **sources(3, {(x, y): (x, y - 5) for x in range(3) for y in (6, 7)}),
        (7, 7): RoomSource(26, (2, 0)),
    }, "Topple (M0002), Jadd (M0006), Menos (M0005), Wendel (M0003) and the proven cave and "
       "tower windows"),
    # The census's proven windows (docs/aom-correspondence.md). The Kraken arena M0023 (5,0) is
    # 20x8: its west half is FFA (0,7) four rows down, its east half (1,7) two rows down.
    0x01: Registration(0x01, {
        (4, 0): RoomSource(17, (1, 6)),
        (7, 0): RoomSource(24, (5, 4), (0, -2)),
        (3, 1): RoomSource(24, (6, 8), (0, -2)),
        (4, 1): RoomSource(24, (7, 8), (0, -2)),
        (7, 1): RoomSource(24, (5, 2), (0, -3)),
        (3, 3): RoomSource(22, (10, 6), (0, -1)),
        (0, 7): RoomSource(23, (5, 0), (0, 4)),
        (1, 7): RoomSource(23, (5, 0), (10, 2)),
    }, "the census's proven windows of map $01"),
    # Topple's houses. Each FFA door script and the AoM door box on the same Topple cell name the
    # interior: 0E(1,0) c(3,3) script_02a6 -> 02(0,0) and in_1 -> M0002 (6,0) (both sell the Key and
    # Mattock); 0E(1,0) c(6,4) script_02a7 -> 02(0,1) and in_2 -> (7,0); 0E(0,1) c(3,4) script_02a9
    # -> 03(0,0) and in_1 -> (5,0); 0E(0,0) c(2,3) script_02aa -> 03(0,1) and in_1 -> (3,0);
    # 0E(0,1) c(7,2) script_02a8 -> 04(0,1) and in_2 -> (4,0) (the inn).
    0x02: Registration(0x02, sources(2, {(0, 0): (6, 0), (0, 1): (7, 0)}),
                       "Topple's shops, location 0 (script_02a6/02a7 from 0E(1,0))"),
    0x03: Registration(0x03, sources(2, {(0, 0): (5, 0), (0, 1): (3, 0)}),
                       "Topple's houses, locations 12 and 10 (script_02a9 from 0E(0,1), script_02aa from 0E(0,0))"),
    0x04: Registration(0x04, sources(2, {(0, 1): (4, 0)}),
                       "Topple's inn, location 12 (script_02a8 from 0E(0,1))"),
    # The Mattock cave. FFA 0D(0,5) touch (8,1) script_039d and 0D(0,7) touch (8,6) script_039e are
    # the cells of M0011 (0,0) EvBoxOne in_1 (8,1) and (0,2) in_1 (8,6); both AoM boxes jump to M0000
    # (9,6), where FFA's script_039c (00(9,6) touch (6,1)) enters 0D(0,7) and AoM's in_2 (6,1.4) enters
    # M0011 (0,2).
    0x0D: Registration(0x0D, sources(11, {(0, 5): (0, 0), (0, 6): (0, 1), (0, 7): (0, 2)}),
                       "the Mattock cave between 00(9,5) and 00(9,6)"),
}


def registration(ffa_map: int) -> Registration:
    if ffa_map not in REGISTRATIONS:
        raise CacheError(f"FFA map ${ffa_map:02x} has no evidenced AoM registration "
                         f"(registered: {', '.join(f'${m:02x}' for m in sorted(REGISTRATIONS))})")
    return REGISTRATIONS[ffa_map]


class CacheRoom:
    """One room state normalized to FFA cells: in the cache, an AoM room clipped to its real extent
    with its local origin at cell (x*10, y*8); after `placed`, an FFA room's 10x8 window."""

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
    if not 0 < rooms <= width * height:
        raise CacheError(f"{path.name} holds {rooms} rooms, outside its {width}x{height} grid")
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


def encode_cache(map_index: int, width: int, height: int, digest: bytes, rooms: list[CacheRoom]) -> bytes:
    """The private cache bytes `read_cache` and `AomWorldGeometry::load` accept."""
    if len(digest) != 32 or not 0 < len(rooms) <= width * height:
        raise CacheError("a cache needs a 32-byte digest and 1..width*height rooms")
    visuals = sum(len(room.visual) for room in rooms)
    collisions = sum(len(room.collision) for room in rooms)
    data = bytearray(CACHE_HEADER.pack(CACHE_MAGIC, CACHE_VERSION, map_index, width, height, len(rooms),
                                       visuals, collisions, digest))
    visual_first = collision_first = 0
    for room in rooms:
        data += CACHE_ROOM.pack(room.x, room.y, 0, 0, visual_first, len(room.visual), collision_first,
                                len(room.collision))
        visual_first += len(room.visual)
        collision_first += len(room.collision)
    for room in rooms:
        for triangle in room.visual:
            data += CACHE_VISUAL_TRIANGLE.pack(*triangle)
    for room in rooms:
        for triangle in room.collision:
            data += CACHE_COLLISION_TRIANGLE.pack(*triangle)
    return bytes(data)


def clip_axis(polygon: list[tuple], axis: int, boundary: float, keep_greater: bool) -> list[tuple]:
    output = []
    for previous, current in zip(polygon[-1:] + polygon[:-1], polygon):
        previous_in = previous[axis] >= boundary if keep_greater else previous[axis] <= boundary
        current_in = current[axis] >= boundary if keep_greater else current[axis] <= boundary
        if current_in != previous_in and abs(current[axis] - previous[axis]) > 1e-12:
            fraction = (boundary - previous[axis]) / (current[axis] - previous[axis])
            output.append(tuple(previous[i] + fraction * (current[i] - previous[i]) for i in range(3)))
        if current_in:
            output.append(current)
    return output


def clip_polygon(triangle: tuple, x0: float, z0: float, x1: float, z1: float) -> list[tuple]:
    """The triangle's (a, b, c, mask) part inside [x0, x1] x [z0, z1] as a polygon of (x, y, z)."""
    polygon = [triangle[0:3], triangle[3:6], triangle[6:9]]
    for axis, boundary, keep_greater in ((0, x0, True), (0, x1, False), (2, z0, True), (2, z1, False)):
        polygon = clip_axis(polygon, axis, boundary, keep_greater)
    return polygon


def fan(polygon: list[tuple], tail: tuple) -> list[tuple]:
    """A convex polygon as triangles, each followed by `tail` (a collision mask, or nothing)."""
    return [(*polygon[0], *polygon[index], *polygon[index + 1], *tail) for index in range(1, len(polygon) - 1)]


def inside_window(triangle: tuple, x0: float, z0: float, x1: float, z1: float) -> bool:
    return all(x0 <= triangle[i] <= x1 and z0 <= triangle[i + 2] <= z1 for i in (0, 3, 6))


def moved(triangle: tuple, dx: float, dz: float) -> tuple:
    values = list(triangle)
    for axis in (0, 3, 6):
        values[axis] += dx
        values[axis + 2] += dz
    return tuple(values)


def window_triangles(triangles: list, dx: float, dz: float, window: tuple[float, float, float, float]) -> list:
    """Triangles moved by (dx, dz) cells and clipped to the window; untouched when already inside."""
    result = []
    for triangle in triangles:
        placed = moved(triangle, dx, dz) if dx or dz else triangle
        if inside_window(placed, *window):
            result.append(placed)
        else:
            result += fan(clip_polygon(placed, *window), placed[9:])
    return result


def placed(room: CacheRoom, ffa_room: tuple[int, int], source: RoomSource) -> CacheRoom:
    """The AoM room's window moved onto the FFA room it models and clipped to its 10x8 cells."""
    dx = ffa_room[0] * ROOM_CELLS_W - room.x * ROOM_CELLS_W - source.offset[0]
    dz = ffa_room[1] * ROOM_CELLS_H - room.y * ROOM_CELLS_H - source.offset[1]
    window = (ffa_room[0] * ROOM_CELLS_W, ffa_room[1] * ROOM_CELLS_H,
              (ffa_room[0] + 1) * ROOM_CELLS_W, (ffa_room[1] + 1) * ROOM_CELLS_H)
    return CacheRoom(ffa_room[0], ffa_room[1], window_triangles(room.visual, dx, dz, window),
                     window_triangles(room.collision, dx, dz, window))


def read_registered_cache(registration: Registration, path: pathlib.Path | None = None) \
        -> tuple[str, list[CacheRoom]]:
    """Each registered AoM window, read from its map's cache and placed on its FFA room.

    `path` overrides the cache of a registration that reads one AoM map."""
    if path is not None and len(registration.aom_maps) != 1:
        raise CacheError(f"FFA map ${registration.ffa_map:02x} reads {registration.label()}; one --cache "
                         f"cannot stand for them")
    caches, digests = {}, []
    for aom_map in registration.aom_maps:
        cache_path = path or registration.cache_path(aom_map)
        map_index, _, _, digest, rooms = read_cache(cache_path)
        if map_index != aom_map:
            raise CacheError(f"{cache_path.name} is M{map_index:04d}; FFA map ${registration.ffa_map:02x} "
                             f"reads M{aom_map:04d} there")
        caches[aom_map] = {(room.x, room.y): room for room in rooms}
        digests.append(digest)
    missing = sorted(source.label() for source in registration.rooms.values()
                     if source.room not in caches[source.aom_map])
    if missing:
        raise CacheError(f"the caches lack registered rooms {missing}")
    return "+".join(digests), [placed(caches[source.aom_map][source.room], ffa, source)
                               for ffa, source in sorted(registration.rooms.items(),
                                                         key=lambda item: (item[0][1], item[0][0]))]


def cross_xz(a, b, x: float, z: float) -> float:
    return (b[0] - a[0]) * (z - a[2]) - (b[2] - a[2]) * (x - a[0])


def inside_xz(a, b, c, x: float, z: float) -> bool:
    ab, bc, ca = cross_xz(a, b, x, z), cross_xz(b, c, x, z), cross_xz(c, a, x, z)
    epsilon = 1e-5
    return (min(ab, bc, ca) >= -epsilon) or (max(ab, bc, ca) <= epsilon)


def edge(a, b, p) -> float:
    """Twice the signed area of triangle (a, b, p); the standard rasterizer edge function."""
    return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])


def lattice_extent(grid: tuple[int, int], per_cell: int) -> tuple[int, int]:
    """The map's (width, height) in lattice samples for a (rooms wide, rooms high) grid."""
    return grid[0] * ROOM_CELLS_W * per_cell, grid[1] * ROOM_CELLS_H * per_cell


def floor_samples(rooms: list[CacheRoom], grid: tuple[int, int], per_cell: int):
    """Every floor-mask collision sample at `per_cell` samples per FFA cell.

    Yields (x, world_z, height, mask, normal_y, inside_room) in lattice sample units, with the
    interpolated height in cells and the triangle's unit normal Y (1 flat, 0 vertical).
    """
    step = 1.0 / per_cell
    map_w, map_h = lattice_extent(grid, per_cell)
    for room in rooms:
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
                    # Registered windows are clipped to their FFA room, so an outside sample is a
                    # placement defect rather than a neighbour's collision.
                    yield x, z, height, triangle[9], normal_y, x_lo <= x < x_hi and z_lo <= z < z_hi


def normal_up(a, b, c) -> float:
    """|unit normal . Y| of a triangle: 1 for a flat floor, 0 for a vertical wall."""
    u = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    v = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    length = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
    return abs(n[1]) / length if length else 0.0


def rasterize_floors(rooms: list[CacheRoom], grid: tuple[int, int], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Sample every room's floor-mask collision at `per_cell` samples per FFA cell.

    Returns {level: {(x, world_z)}} in lattice units, where level is the interpolated height
    rounded to the same lattice, plus the retained and out-of-room sample counts.
    """
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    retained = rejected = 0
    for x, z, height, _, _, inside_room in floor_samples(rooms, grid, per_cell):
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


def top_floors(rooms: list[CacheRoom], grid: tuple[int, int], per_cell: int) -> dict[tuple[int, int], TopFloor]:
    """{(x, world_z): TopFloor} for every sample some room-owned floor covers (world frame)."""
    stacks: dict[tuple[int, int], list[tuple[float, int, float]]] = collections.defaultdict(list)
    for x, z, height, mask, normal_y, inside_room in floor_samples(rooms, grid, per_cell):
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
        for triangle in room.collision:
            if triangle[9] & mask and normal_up(triangle[0:3], triangle[3:6], triangle[6:9]) < max_normal_y:
                yield (room.x, room.y), triangle


def visible_source_floors(occupied: dict[int, set[tuple[int, int]]], grid: tuple[int, int], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Inverse-project world floors into FFA's source picture on the same lattice.

    `source_z = world_z - level`. Interiors and hidden layers put several floors on one source
    pixel; the highest is the only one an orthographic camera can see there.
    """
    map_w, map_h = lattice_extent(grid, per_cell)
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


def visual_source_heights(rooms: list[CacheRoom], grid: tuple[int, int], per_cell: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int]:
    """Exact visual fallback for source pixels no room-owned collision floor reaches.

    Rasterizes AoM's visual triangles under FFA's `source_z = world_z - height` projection with a
    depth test, keeping the nearest surface's height at each source sample.
    """
    map_w, map_h = lattice_extent(grid, per_cell)
    depth = [-math.inf] * (map_w * map_h)
    sampled: list[float | None] = [None] * (map_w * map_h)
    faces = 0
    for room in rooms:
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
