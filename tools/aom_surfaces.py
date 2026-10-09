#!/usr/bin/env python3
"""AoM's visual surfaces per FFA cell: what each cell's top is, what its faces are and what AoM shows
where FFA drew the cell's picture.

`tools/aom_world_import.py` decodes each room's `.smdl` (tools/aom_smdl.py) and its `.odt` object
placements into the private `M####.aomsurfaces` beside the collision cache: per room its texture
names and textured triangles, and its placed objects (kind number and position), clipped to the
room's extent and normalized to cells in the cache's room-local frame. A committed table per AoM
map, `data/diorama/aom-surfaces/M####.txt` (`CLASS texture...`), names what each texture is and what
each placed object kind `object_NN` is; names and kind numbers only, no AoM data. Classification
places the registered windows on their FFA rooms as `tools/aom_world_cache.py` does and samples
PER_CELL x PER_CELL points per cell:

* top: the class of the highest upward surface at most samples; a standing object (an AoM mesh of
  tree, house or fixture) is the top of the cells whose centres its footprint covers, or of the
  cell under its footprint's centre, and a placed object is the top of the cell it stands in;
* face: the class with the most steep area among the faces a cell owns, the higher of the two cells
  a face separates;
* seen: what FFA's picture of the cell shows, the nearest surface under FFA's source projection
  (x, z - y) at most samples, `CLASS-face` when it is steep;
* corner: `nw`, `ne`, `sw` or `se` when AoM's top surface cuts the cell along a diagonal, the high
  half being the triangle at that corner: its samples off the diagonal split into a high and a low
  group a level or more apart (samples under a steep face have no top), and the corner triangle holds
  the high ones at CORNER_FIT or better.

Offline maintainer use: tools/room_draft.py writes the classes into the terrain files.

    uv run --frozen python tools/aom_surfaces.py --selftest
"""

from __future__ import annotations

import argparse
import collections
import math
import pathlib
import struct

import aom_world_cache as cache

ROOT = pathlib.Path(__file__).resolve().parents[1]
TABLE_DIR = ROOT / "data/diorama/aom-surfaces"

SURFACE_MAGIC, SURFACE_VERSION = b"FFAAOMSF", 2
SURFACE_HEADER = struct.Struct("<8s3I32s")
SURFACE_ROOM = struct.Struct("<2H3I")
SURFACE_TRIANGLE = struct.Struct("<9f2H")
SURFACE_OBJECT = struct.Struct("<I3f")
# A placed object's name in the surface table: its kind number from the room's .odt.
OBJECT_NAME = "object_{:02d}"

# Ground classes are the world's surfaces, objects stand on a cell; decals lie on other surfaces.
GROUND = ("grass", "path", "rock", "vine", "water", "lava", "bridge", "stairs", "floor", "wall")
OBJECTS = ("tree", "bush", "boulder", "house", "fixture")
SKIPPED = ("decal",)
CLASSES = GROUND + OBJECTS + SKIPPED
NONE = "."
FACE_SUFFIX = "-face"

PER_CELL = 4
UPRIGHT_NORMAL_Y = 0.7
FACE_PROBE = 0.25
CORNERS = ("nw", "ne", "sw", "se")
CORNER_FIT = 0.9


class SurfaceError(ValueError):
    """A reason no classes were produced."""


class SurfaceRoom:
    """One AoM room's textured triangles, (ax, ay, az, bx, by, bz, cx, cy, cz, texture, mesh), and its
    placed objects, (kind, x, y, z)."""

    __slots__ = ("x", "y", "textures", "triangles", "objects")

    def __init__(self, x: int, y: int, textures: list[str], triangles: list[tuple],
                 objects: list[tuple] | None = None) -> None:
        self.x, self.y, self.textures, self.triangles = x, y, textures, triangles
        self.objects = objects or []


def surfaces_path(aom_map: int) -> pathlib.Path:
    return cache.CACHE_DIR / f"M{aom_map:04d}.aomsurfaces"


def encode(aom_map: int, digest: bytes, rooms: list[SurfaceRoom]) -> bytes:
    if len(digest) != 32:
        raise SurfaceError("a surface cache needs a 32-byte digest")
    data = bytearray(SURFACE_HEADER.pack(SURFACE_MAGIC, SURFACE_VERSION, aom_map, len(rooms), digest))
    for room in rooms:
        names = "\0".join(room.textures).encode("latin-1")
        data += SURFACE_ROOM.pack(room.x, room.y, len(names), len(room.triangles), len(room.objects)) + names
        for triangle in room.triangles:
            data += SURFACE_TRIANGLE.pack(*triangle)
        for placed in room.objects:
            data += SURFACE_OBJECT.pack(*placed)
    return bytes(data)


def read(path: pathlib.Path) -> tuple[int, str, list[SurfaceRoom]]:
    return decode(path.read_bytes(), path.name)


def decode(data: bytes, name: str) -> tuple[int, str, list[SurfaceRoom]]:
    if len(data) < SURFACE_HEADER.size:
        raise SurfaceError(f"{name} is shorter than its header")
    magic, version, aom_map, count, digest = SURFACE_HEADER.unpack_from(data)
    if magic != SURFACE_MAGIC or version != SURFACE_VERSION:
        raise SurfaceError(f"{name} magic or version is unsupported")
    offset, rooms = SURFACE_HEADER.size, []
    for _ in range(count):
        x, y, names_size, triangles, objects = SURFACE_ROOM.unpack_from(data, offset)
        offset += SURFACE_ROOM.size
        textures = data[offset:offset + names_size].decode("latin-1").split("\0") if names_size else []
        offset += names_size
        rows = [SURFACE_TRIANGLE.unpack_from(data, offset + index * SURFACE_TRIANGLE.size)
                for index in range(triangles)]
        offset += triangles * SURFACE_TRIANGLE.size
        placed = [SURFACE_OBJECT.unpack_from(data, offset + index * SURFACE_OBJECT.size)
                  for index in range(objects)]
        offset += objects * SURFACE_OBJECT.size
        if any(row[9] >= len(textures) for row in rows):
            raise SurfaceError(f"{name} room ({x},{y}) names a texture outside its list")
        rooms.append(SurfaceRoom(x, y, textures, rows, placed))
    if offset != len(data):
        raise SurfaceError(f"{name} is {len(data)} bytes, its rooms end at {offset}")
    return aom_map, digest.hex(), rooms


def parse_table(text: str, source: str) -> dict:
    """`CLASS texture... [in X,Y...]` lines -> {texture: class, (texture, (x, y)): class}; a line
    scoped to AoM rooms names what a texture is there, where the map reuses it for something else.
    A placed object's kind is named like a texture, `object_NN`, and must be an object class or a
    decal (an AoM decoration FFA draws nothing for)."""
    table: dict = {}
    for number, raw in enumerate(text.splitlines(), 1):
        fields = raw.split("#", 1)[0].split()
        if not fields:
            continue
        rooms = [None]
        if "in" in fields:
            at = fields.index("in")
            try:
                rooms = [tuple(int(value) for value in room.split(",")) for room in fields[at + 1:]]
            except ValueError:
                rooms = []
            fields = fields[:at]
            if not rooms or any(len(room) != 2 for room in rooms):
                raise SurfaceError(f"{source}:{number}: `in` needs AoM rooms as X,Y")
        if not fields or fields[0] not in CLASSES or len(fields) < 2:
            raise SurfaceError(f"{source}:{number}: expected one of {' '.join(CLASSES)} and its textures")
        for texture in fields[1:]:
            if texture.startswith("object_") and fields[0] not in OBJECTS + SKIPPED:
                raise SurfaceError(f"{source}:{number}: a placed object must be one of {' '.join(OBJECTS + SKIPPED)}")
            for room in rooms:
                key = texture if room is None else (texture, room)
                if key in table:
                    raise SurfaceError(f"{source}:{number}: {texture} is named twice")
                table[key] = fields[0]
    return table


def load_table(aom_map: int) -> dict:
    path = TABLE_DIR / f"M{aom_map:04d}.txt"
    if not path.is_file():
        raise SurfaceError(f"M{aom_map:04d} has no surface table at {path.relative_to(ROOT)}")
    return parse_table(path.read_text(encoding="utf-8"), str(path.relative_to(ROOT)))


def classed(room: SurfaceRoom, table: dict, label: str) -> list[tuple]:
    """The room's triangles with their class name in place of the texture; decals dropped."""
    names = [table.get((texture, (room.x, room.y)), table.get(texture)) for texture in room.textures]
    unnamed = sorted({room.textures[t[9]] for t in room.triangles if names[t[9]] is None})
    if unnamed:
        raise SurfaceError(f"{label} uses textures its surface table does not name: {' '.join(unnamed)}")
    return [(*t[:9], names[t[9]], t[10]) for t in room.triangles if names[t[9]] not in SKIPPED]


def classed_objects(room: SurfaceRoom, table: dict, label: str) -> list[tuple]:
    """The room's placed objects as (class, x, y, z); decals dropped."""
    names = {kind: table.get((OBJECT_NAME.format(kind), (room.x, room.y)), table.get(OBJECT_NAME.format(kind)))
             for kind, *_ in room.objects}
    unnamed = sorted(OBJECT_NAME.format(kind) for kind, name in names.items() if name is None)
    if unnamed:
        raise SurfaceError(f"{label} places objects its surface table does not name: {' '.join(unnamed)}")
    return [(names[kind], x, y, z) for kind, x, y, z in room.objects if names[kind] not in SKIPPED]


def registered(registration: cache.Registration, ffa_rooms: list[tuple[int, int]]) -> tuple[list, list]:
    """Classed triangles and placed objects of the registered windows of `ffa_rooms`, in FFA map cells."""
    loaded, tables = {}, {}
    triangles, objects = [], []
    for ffa in ffa_rooms:
        source = registration.rooms.get(ffa)
        if source is None:
            continue
        if source.aom_map not in loaded:
            path = surfaces_path(source.aom_map)
            if not path.is_file():
                raise SurfaceError(f"no private AoM surfaces at {path}; build them with tools/aom_world_import.py")
            loaded[source.aom_map] = {(room.x, room.y): room for room in read(path)[2]}
            tables[source.aom_map] = load_table(source.aom_map)
        room = loaded[source.aom_map].get(source.room)
        if room is None:
            continue
        # Mesh numbers are per room; a window's meshes stay apart from every other window's.
        local = [(*t[:10], (ffa, t[10])) for t in classed(room, tables[source.aom_map], source.label())]
        triangles += cache.placed(cache.CacheRoom(room.x, room.y, local, []), ffa, source).visual
        dx = ffa[0] * cache.ROOM_CELLS_W - room.x * cache.ROOM_CELLS_W - source.offset[0]
        dz = ffa[1] * cache.ROOM_CELLS_H - room.y * cache.ROOM_CELLS_H - source.offset[1]
        for name, x, y, z in classed_objects(room, tables[source.aom_map], source.label()):
            x, z = x + dx, z + dz
            if ffa[0] * cache.ROOM_CELLS_W <= x < (ffa[0] + 1) * cache.ROOM_CELLS_W \
                    and ffa[1] * cache.ROOM_CELLS_H <= z < (ffa[1] + 1) * cache.ROOM_CELLS_H:
                objects.append((name, x, y, z))
    return triangles, objects


def normal(t) -> tuple[float, float, float, float]:
    """Unit normal (x, y, z) and the triangle's area."""
    u = (t[3] - t[0], t[4] - t[1], t[5] - t[2])
    v = (t[6] - t[0], t[7] - t[1], t[8] - t[2])
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    length = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
    if length == 0:
        return 0.0, 0.0, 0.0, 0.0
    return n[0] / length, n[1] / length, n[2] / length, length / 2


def rasterize(points, sample):
    """Calls sample(px, py, weights) for each lattice sample centre inside the 2-D triangle."""
    (ax, ay), (bx, by), (cx, cy) = points
    denominator = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
    if abs(denominator) < 1e-12:
        return
    for py in range(math.floor(min(ay, by, cy)), math.ceil(max(ay, by, cy)) + 1):
        for px in range(math.floor(min(ax, bx, cx)), math.ceil(max(ax, bx, cx)) + 1):
            x, y = px + 0.5, py + 0.5
            wa = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / denominator
            wb = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / denominator
            wc = 1.0 - wa - wb
            if min(wa, wb, wc) >= -1e-9:
                sample(px, py, (wa, wb, wc))


def majority(samples: dict[tuple[int, int], str]) -> dict[tuple[int, int], str]:
    """Per cell, the class at most of its samples (ties to the first class in CLASSES order)."""
    counts: dict[tuple[int, int], collections.Counter] = collections.defaultdict(collections.Counter)
    for (px, py), name in samples.items():
        counts[(px // PER_CELL, py // PER_CELL)][name] += 1
    return {cell: max(counter, key=lambda name: (counter[name], -order(name))) for cell, counter in counts.items()}


def order(name: str) -> int:
    return CLASSES.index(name.removesuffix(FACE_SUFFIX)) * 2 + name.endswith(FACE_SUFFIX)


class CellSurfaces:
    """Top, face and seen class per FFA map cell, from classed triangles and placed objects in FFA
    map cells."""

    def __init__(self, triangles: list[tuple], objects: list[tuple] | None = None) -> None:
        self.tops, self.heights, samples = self._tops(triangles)
        self.corners = self._corners(samples)
        self.objects = self._objects(triangles, objects or [])
        self.faces = self._faces(triangles)
        self.seen = self._seen(triangles)

    def top(self, cell: tuple[int, int]) -> str:
        return self.objects.get(cell) or self.tops.get(cell, NONE)

    def face(self, cell: tuple[int, int]) -> str:
        return self.faces.get(cell, NONE)

    def seen_at(self, cell: tuple[int, int]) -> str:
        return self.seen.get(cell, NONE)

    def corner(self, cell: tuple[int, int]) -> str:
        return self.corners.get(cell, NONE)

    @staticmethod
    def _tops(triangles):
        height: dict[tuple[int, int], float] = {}
        name: dict[tuple[int, int], str] = {}
        for t in triangles:
            if t[9] in OBJECTS or normal(t)[1] <= UPRIGHT_NORMAL_Y:
                continue
            points = [(t[i] * PER_CELL, t[i + 2] * PER_CELL) for i in (0, 3, 6)]

            def sample(px, py, w, t=t):
                y = w[0] * t[1] + w[1] * t[4] + w[2] * t[7]
                if y > height.get((px, py), -math.inf):
                    height[(px, py)], name[(px, py)] = y, t[9]
            rasterize(points, sample)
        cells: dict[tuple[int, int], float] = {}
        for (px, py), y in height.items():
            cell = (px // PER_CELL, py // PER_CELL)
            cells[cell] = max(cells.get(cell, -math.inf), y)
        return majority(name), cells, height

    @staticmethod
    def _corners(samples):
        by_cell: dict[tuple[int, int], list] = collections.defaultdict(list)
        for (px, py), y in samples.items():
            by_cell[(px // PER_CELL, py // PER_CELL)].append((px % PER_CELL, py % PER_CELL, y))
        corners = {}
        for cell, points in by_cell.items():
            low, high = min(y for *_, y in points), max(y for *_, y in points)
            if high - low < 1 or len(points) < PER_CELL * PER_CELL // 2:
                continue
            middle = (low + high) / 2
            best, best_fit = None, 0.0
            for corner in CORNERS:
                judged = matched = 0
                for i, j, y in points:
                    # Diagonal coordinate from the corner: < 0 inside its triangle, 0 on the diagonal.
                    u = i if corner[1] == "w" else PER_CELL - 1 - i
                    v = j if corner[0] == "n" else PER_CELL - 1 - j
                    side = u + v - (PER_CELL - 1)
                    if side == 0:
                        continue
                    judged += 1
                    matched += (side < 0) == (y > middle)
                if matched / judged > best_fit:
                    best, best_fit = corner, matched / judged
            if best_fit >= CORNER_FIT:
                corners[cell] = best
        return corners

    @staticmethod
    def _objects(triangles, placed):
        meshes: dict = collections.defaultdict(list)
        for t in triangles:
            if t[9] in OBJECTS:
                meshes[t[10]].append(t)
        claims: dict[tuple[int, int], collections.Counter] = collections.defaultdict(collections.Counter)
        for name, x, _, z in placed:
            claims[(math.floor(x), math.floor(z))][name] += 1.0
        for mesh in meshes.values():
            area: collections.Counter = collections.Counter()
            for t in mesh:
                area[t[9]] += normal(t)[3]
            name = max(area, key=lambda key: (area[key], -order(key)))
            xs = [t[i] for t in mesh for i in (0, 3, 6)]
            zs = [t[i] for t in mesh for i in (2, 5, 8)]
            x0, x1, z0, z1 = min(xs), max(xs), min(zs), max(zs)
            cells = [(x, z) for x in range(math.floor(x0), math.ceil(x1)) for z in range(math.floor(z0), math.ceil(z1))
                     if x0 <= x + 0.5 <= x1 and z0 <= z + 0.5 <= z1]
            for cell in cells or [(math.floor((x0 + x1) / 2), math.floor((z0 + z1) / 2))]:
                claims[cell][name] += sum(area.values())
        return {cell: max(counter, key=lambda key: (counter[key], -order(key))) for cell, counter in claims.items()}

    def _faces(self, triangles):
        area: dict[tuple[int, int], collections.Counter] = collections.defaultdict(collections.Counter)
        for t in triangles:
            nx, ny, nz, size = normal(t)
            if t[9] in OBJECTS or abs(ny) > UPRIGHT_NORMAL_Y or size == 0:
                continue
            horizontal = math.hypot(nx, nz)
            cx, cz = (t[0] + t[3] + t[6]) / 3, (t[2] + t[5] + t[8]) / 3
            dx, dz = nx / horizontal * FACE_PROBE, nz / horizontal * FACE_PROBE
            a = (math.floor(cx + dx), math.floor(cz + dz))
            b = (math.floor(cx - dx), math.floor(cz - dz))
            ha, hb = self.heights.get(a, -math.inf), self.heights.get(b, -math.inf)
            if ha == hb:
                continue
            area[a if ha > hb else b][t[9]] += size
        return {cell: max(counter, key=lambda name: (counter[name], -order(name)))
                for cell, counter in area.items()}

    @staticmethod
    def _seen(triangles):
        depth: dict[tuple[int, int], float] = {}
        name: dict[tuple[int, int], str] = {}
        for t in triangles:
            upright = abs(normal(t)[1]) <= UPRIGHT_NORMAL_Y
            label = t[9] + FACE_SUFFIX if upright else t[9]
            points = [(t[i] * PER_CELL, (t[i + 2] - t[i + 1]) * PER_CELL) for i in (0, 3, 6)]

            def sample(px, py, w, t=t, label=label):
                near = sum(w[k] * (t[3 * k + 2] + t[3 * k + 1]) for k in range(3))
                if near > depth.get((px, py), -math.inf):
                    depth[(px, py)], name[(px, py)] = near, label
            rasterize(points, sample)
        return majority(name)


RECORDS = ("top-row", "face-row", "seen-row", "corner-row")
BLOCK_COMMENT = ("# AoM's surfaces (tools/aom_surfaces.py): each cell's top, its faces, what FFA's picture shows "
                 "and its diagonal corner.")


def continuous(registration: cache.Registration, room: tuple[int, int]) -> list[tuple[int, int]]:
    """The room and its neighbours whose windows continue its AoM window: same map, same shift."""
    own = registration.rooms.get(room)
    if own is None:
        raise SurfaceError(f"FFA map ${registration.ffa_map:02x} room {room} has no registered AoM window")
    shift = (own.room[0] - room[0], own.room[1] - room[1])
    result = []
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            other = (room[0] + dx, room[1] + dz)
            source = registration.rooms.get(other)
            if source and source.aom_map == own.aom_map and source.offset == own.offset \
                    and (source.room[0] - other[0], source.room[1] - other[1]) == shift:
                result.append(other)
    return result


def room_rows(registration: cache.Registration, room: tuple[int, int]) -> list[str]:
    """The surface block of one FFA room's terrain file."""
    return [BLOCK_COMMENT, *rows(CellSurfaces(*registered(registration, continuous(registration, room))), room)]


def with_rows(text: str, block: list[str]) -> str:
    """The terrain file text with its surface block replaced by `block`, appended after the rest."""
    kept = [line for line in text.rstrip("\n").split("\n")
            if line != BLOCK_COMMENT and (line.split() or [""])[0] not in RECORDS]
    while kept and not kept[-1].strip():
        kept.pop()
    return "\n".join(kept + [""] + block) + "\n"


def rows(surfaces: CellSurfaces, room: tuple[int, int]) -> list[str]:
    """The room's `top-row`, `face-row`, `seen-row` and `corner-row` records."""
    lines = []
    for record, lookup in zip(RECORDS, (surfaces.top, surfaces.face, surfaces.seen_at, surfaces.corner)):
        for z in range(cache.ROOM_CELLS_H):
            cells = [lookup((room[0] * cache.ROOM_CELLS_W + x, room[1] * cache.ROOM_CELLS_H + z))
                     for x in range(cache.ROOM_CELLS_W)]
            lines.append(f"{record} {z}  " + " ".join(cells))
    return lines


def selftest() -> int:
    table = parse_table("rock ground_04\ngrass ground_06  # lawn\ntree tree_01 object_01\nwall tree_01 in 3,0\n"
                        "bush object_03\n", "test")
    assert table == {"ground_04": "rock", "ground_06": "grass", "tree_01": "tree", ("tree_01", (3, 0)): "wall",
                     "object_01": "tree", "object_03": "bush"}, table
    assert classed(SurfaceRoom(3, 0, ["tree_01"], [(0.0,) * 9 + (0, 0)]), table, "test")[0][9] == "wall"
    for broken in ("magma x\n", "rock\n", "rock a\ngrass a\n", "rock a in\n", "rock a in 3\n", "rock in 3,0\n",
                   "rock object_01\n"):
        try:
            parse_table(broken, "test")
        except SurfaceError:
            continue
        raise AssertionError(f"table {broken!r} parsed")
    room = SurfaceRoom(1, 0, ["ground_04", "ground_06", "tree_01"], [
        # A rock shelf one cell up over cells (0..2, 0..1) and its south cliff on z = 2.
        (0.0, 1.0, 0.0, 2.0, 1.0, 2.0, 2.0, 1.0, 0.0, 0, 0), (0.0, 1.0, 0.0, 0.0, 1.0, 2.0, 2.0, 1.0, 2.0, 0, 0),
        (0.0, 0.0, 2.0, 2.0, 0.0, 2.0, 2.0, 1.0, 2.0, 1, 0), (0.0, 0.0, 2.0, 2.0, 1.0, 2.0, 0.0, 1.0, 2.0, 1, 0),
        # The ground below, level 0, rows 2..3.
        (0.0, 0.0, 2.0, 2.0, 0.0, 4.0, 2.0, 0.0, 2.0, 0, 0), (0.0, 0.0, 2.0, 0.0, 0.0, 4.0, 2.0, 0.0, 4.0, 0, 0),
        # A one-card tree inside cell (4, 0) and a wide object covering the centres of (7, 1) and (8, 1).
        (4.1, 0.0, 0.5, 4.9, 0.0, 0.5, 4.5, 1.5, 0.5, 2, 1),
        (6.9, 0.0, 0.9, 9.1, 0.0, 2.1, 9.1, 1.0, 0.9, 2, 2),
    ], [(1, 2.5, 1.0, 0.5), (3, 0.5, 0.0, 3.5)])  # a placed tree on the shelf and a bush below
    decoded = decode(encode(0, bytes(32), [room]), "test")
    stored = [SURFACE_TRIANGLE.unpack(SURFACE_TRIANGLE.pack(*t)) for t in room.triangles]
    assert decoded[2][0].textures == room.textures and decoded[2][0].triangles == stored \
        and decoded[2][0].objects == room.objects
    placed = classed_objects(room, table, "test")
    assert placed == [("tree", 2.5, 1.0, 0.5), ("bush", 0.5, 0.0, 3.5)], placed
    surfaces = CellSurfaces(classed(room, table, "test"), placed)
    assert surfaces.top((0, 0)) == "rock" and surfaces.top((1, 3)) == "rock", surfaces.tops
    assert surfaces.face((0, 1)) == "grass" and surfaces.face((0, 2)) == NONE, surfaces.faces
    # The shelf top shows one row north of its cells; the cliff fills the row it stands on.
    assert surfaces.seen_at((0, 0)) == "rock" and surfaces.seen_at((0, 1)) == "grass-face", surfaces.seen
    assert surfaces.seen_at((0, 2)) == "rock", surfaces.seen
    assert surfaces.top((4, 0)) == "tree" and surfaces.top((5, 0)) == NONE, surfaces.objects
    assert surfaces.top((2, 0)) == "tree" and surfaces.top((0, 3)) == "bush", surfaces.objects
    assert sorted(surfaces.objects) == [(0, 3), (2, 0), (4, 0), (7, 1), (8, 1)], surfaces.objects
    lines = rows(surfaces, (0, 0))
    assert lines[0] == "top-row 0  rock rock tree . tree . . . . ." and len(lines) == 32, lines
    assert all(surfaces.corner((x, z)) == NONE for x in range(10) for z in range(4)), surfaces.corners
    # A cell (0, 0) whose north-east triangle is a level above the rest.
    ramp = [(0.0, 1.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, "rock", 0), (0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 1.0, "grass", 1)]
    assert CellSurfaces(ramp).corner((0, 0)) == "ne", CellSurfaces(ramp).corners
    terrain = "level-row 0  0\n\n" + "\n".join(["old", "top-row 0  x"]) + "\n"
    assert with_rows(terrain, ["new"]) == "level-row 0  0\n\nold\n\nnew\n", with_rows(terrain, ["new"])
    for unnamed in (lambda: classed(SurfaceRoom(0, 0, ["sky_04"], [(0.0,) * 9 + (0, 0)]), table, "test"),
                    lambda: classed_objects(SurfaceRoom(0, 0, [], [], [(9, 0.5, 0.0, 0.5)]), table, "test")):
        try:
            unnamed()
        except SurfaceError:
            continue
        raise AssertionError("an unnamed texture or object kind classified")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    if not parser.parse_args().selftest:
        parser.error("only --selftest runs here; tools/room_draft.py surfaces writes the classes")
    return selftest()


if __name__ == "__main__":
    raise SystemExit(main())
