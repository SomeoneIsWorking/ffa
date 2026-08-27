#!/usr/bin/env python3
"""Pure collision-to-voxel-topology operations for ``generate_world_terrain.py``.

The authoring resolution is deliberately the renderer's terrain resolution: four voxels per FFA
metatile cell.  AoM floor triangles are sampled into that map-space grid, then losslessly packed
into rectangles.  Rectangles avoid inventing hole semantics that the runtime's simple support
polygon format cannot represent; adjacent rectangles at the same level hide their shared skirts.
"""
from __future__ import annotations

import collections
import dataclasses
import math
import pathlib
import struct


VOXELS_PER_CELL = 4
AOM_UNITS_PER_CELL = 30.0
MAP_CELLS_W = 16 * 10
MAP_CELLS_H = 16 * 8
MAP_VOXELS_W = MAP_CELLS_W * VOXELS_PER_CELL
MAP_VOXELS_H = MAP_CELLS_H * VOXELS_PER_CELL


@dataclasses.dataclass(frozen=True)
class Triangle:
    a: tuple[float, float, float]
    b: tuple[float, float, float]
    c: tuple[float, float, float]
    mask: int


@dataclasses.dataclass
class CollisionStats:
    triangles: int = 0
    floor_mask: int = 0
    projected: int = 0
    horizontal: int = 0
    slopes: int = 0
    accepted: int = 0
    rejected_nonpositive: int = 0
    quantized_samples: int = 0
    max_quantization_error: float = 0.0


@dataclasses.dataclass(frozen=True)
class Support:
    level_quarters: int
    outline: tuple[tuple[int, int], ...]


def parse_scol(data: bytes) -> list[Triangle]:
    """Parse the fully evidenced triangle and vec3 fields of an AoM SCol mesh."""
    if len(data) < 52 or data[:4] != b"SCol":
        raise ValueError("not an SCol collision mesh")
    fields = struct.unpack_from("<12i", data, 4)
    _, triangle_count, triangle_offset, min_index, max_index, _, _, _, total, vec_count, vec_offset, _ = fields
    if total != len(data):
        raise ValueError(f"SCol header size {total} != file size {len(data)}")
    if triangle_count < 0 or triangle_offset < 0 or triangle_offset + triangle_count * 40 != vec_offset:
        raise ValueError("SCol triangle array does not abut vec3 pool")
    if vec_count < 0 or vec_offset < 0 or vec_offset + vec_count * 12 != len(data):
        raise ValueError("SCol vec3 pool does not end at EOF")
    if not (0 <= min_index < vec_count and 0 <= max_index < vec_count):
        raise ValueError("SCol AABB indices are outside the vec3 pool")

    def vector(index: int) -> tuple[float, float, float]:
        if not 0 <= index < vec_count:
            raise ValueError(f"SCol triangle vec3 index {index} is outside {vec_count} vectors")
        return struct.unpack_from("<fff", data, vec_offset + index * 12)

    triangles = []
    for index in range(triangle_count):
        offset = triangle_offset + index * 40
        ai, bi, ci = struct.unpack_from("<III", data, offset)
        mask = struct.unpack_from("<I", data, offset + 36)[0]
        triangles.append(Triangle(vector(ai), vector(bi), vector(ci), mask))
    return triangles


def _cross_xz(a: tuple[float, float, float], b: tuple[float, float, float],
              c: tuple[float, float, float]) -> float:
    return (b[0] - a[0]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[0] - a[0])


def _inside_xz(px: float, pz: float, triangle: Triangle) -> bool:
    point = (px, 0.0, pz)
    ab = _cross_xz(triangle.a, triangle.b, point)
    bc = _cross_xz(triangle.b, triangle.c, point)
    ca = _cross_xz(triangle.c, triangle.a, point)
    epsilon = 1e-5
    return (ab >= -epsilon and bc >= -epsilon and ca >= -epsilon) or \
           (ab <= epsilon and bc <= epsilon and ca <= epsilon)


def _height_at_xz(px: float, pz: float, triangle: Triangle) -> float:
    denominator = _cross_xz(triangle.a, triangle.b, triangle.c)
    point = (px, 0.0, pz)
    wa = _cross_xz(triangle.b, triangle.c, point) / denominator
    wb = _cross_xz(triangle.c, triangle.a, point) / denominator
    wc = 1.0 - wa - wb
    return wa * triangle.a[1] + wb * triangle.b[1] + wc * triangle.c[1]


def rasterize_floor_triangles(triangles: list[Triangle], stats: CollisionStats | None = None,
                              *, include_nonpositive: bool = False) \
        -> dict[int, set[tuple[int, int]]]:
    """Return terrain voxels keyed by quarter-cell elevation.

    Triangles participating in AoM's documented GetFloor mask are sampled at the centre of each
    renderer-sized terrain voxel. Elevation is quantized to that same 1/4-cell voxel grid. This
    preserves ramps as stepped voxels instead of discarding them or pretending they are flat.
    """
    if stats is None:
        stats = CollisionStats()
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    units_per_voxel = AOM_UNITS_PER_CELL / VOXELS_PER_CELL
    for triangle in triangles:
        stats.triangles += 1
        if triangle.mask & 0x7 == 0:
            continue
        stats.floor_mask += 1
        area = abs(_cross_xz(triangle.a, triangle.b, triangle.c))
        if area <= 1e-4:
            continue
        stats.projected += 1
        heights = (triangle.a[1], triangle.b[1], triangle.c[1])
        if max(heights) - min(heights) <= 1e-3:
            stats.horizontal += 1
        else:
            stats.slopes += 1

        min_x = max(0, math.floor(min(triangle.a[0], triangle.b[0], triangle.c[0]) / units_per_voxel))
        max_x = min(MAP_VOXELS_W, math.ceil(max(triangle.a[0], triangle.b[0], triangle.c[0]) / units_per_voxel))
        min_z = max(0, math.floor(min(triangle.a[2], triangle.b[2], triangle.c[2]) / units_per_voxel))
        max_z = min(MAP_VOXELS_H, math.ceil(max(triangle.a[2], triangle.b[2], triangle.c[2]) / units_per_voxel))
        accepted = False
        saw_sample = False
        for z in range(min_z, max_z):
            sample_z = (z + 0.5) * units_per_voxel
            for x in range(min_x, max_x):
                sample_x = (x + 0.5) * units_per_voxel
                if _inside_xz(sample_x, sample_z, triangle):
                    saw_sample = True
                    level_float = _height_at_xz(sample_x, sample_z, triangle) / AOM_UNITS_PER_CELL
                    level_quarters = round(level_float * VOXELS_PER_CELL)
                    error = abs(level_float - level_quarters / VOXELS_PER_CELL)
                    stats.max_quantization_error = max(stats.max_quantization_error, error)
                    if error > 1e-5:
                        stats.quantized_samples += 1
                    if level_quarters <= 0 and not include_nonpositive:
                        continue
                    occupied[level_quarters].add((x, z))
                    accepted = True
        if accepted:
            stats.accepted += 1
        elif saw_sample:
            stats.rejected_nonpositive += 1
    return dict(occupied)


def _inside_polygon(x: float, z: float, points: list[tuple[float, float]]) -> bool:
    inside = False
    previous = points[-1]
    for current in points:
        ax, az = previous
        bx, bz = current
        cross = (x - ax) * (bz - az) - (z - az) * (bx - ax)
        if abs(cross) <= 1e-7 and min(ax, bx) <= x <= max(ax, bx) and min(az, bz) <= z <= max(az, bz):
            return True
        if (az > z) != (bz > z) and x < (bx - ax) * (z - az) / (bz - az) + ax:
            inside = not inside
        previous = current
    return inside


def parse_seed_supports(path: pathlib.Path, *, world_space: bool = False) \
        -> tuple[list[str], dict[int, set[tuple[int, int]]]]:
    """Read supports verbatim and rasterize source-picture or emitted world cells."""
    lines = []
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        body = raw.split("#", 1)[0].split()
        if not body:
            continue
        if body[0] == "climb":
            continue  # derived climb links are not support topology; supports are the seed surface
        if body[0] != "support" or len(body) < 9:
            raise ValueError(f"{path}:{number}: expected a support record")
        coordinate_start = 4
        source_projected = False
        while coordinate_start < len(body) and "=" in body[coordinate_start]:
            option = body[coordinate_start]
            if option.startswith("projection="):
                projection = option.removeprefix("projection=")
                if projection not in ("source", "world"):
                    raise ValueError(f"{path}:{number}: projection must be source or world")
                source_projected = projection == "source"
            elif option.startswith("closure="):
                if option.removeprefix("closure=") not in ("skirts", "facades"):
                    raise ValueError(f"{path}:{number}: closure must be skirts or facades")
            else:
                raise ValueError(f"{path}:{number}: unknown support option {option!r}")
            coordinate_start += 1
        if len(body[coordinate_start:]) < 6 or len(body[coordinate_start:]) % 2:
            raise ValueError(f"{path}:{number}: expected at least three support x/z pairs")
        try:
            level = round(float(body[2].removeprefix("level=")) * VOXELS_PER_CELL)
            points = [(float(body[i]), float(body[i + 1])) for i in range(coordinate_start, len(body), 2)]
        except ValueError as exc:
            raise ValueError(f"{path}:{number}: invalid support number") from exc
        lines.append(" ".join(body))
        min_x = max(0, math.floor(min(point[0] for point in points) * VOXELS_PER_CELL))
        max_x = min(MAP_VOXELS_W, math.ceil(max(point[0] for point in points) * VOXELS_PER_CELL))
        min_z = max(0, math.floor(min(point[1] for point in points) * VOXELS_PER_CELL))
        max_z = min(MAP_VOXELS_H, math.ceil(max(point[1] for point in points) * VOXELS_PER_CELL))
        for z in range(min_z, max_z):
            for x in range(min_x, max_x):
                if _inside_polygon((x + 0.5) / VOXELS_PER_CELL, (z + 0.5) / VOXELS_PER_CELL, points):
                    world_z = z + level if world_space and source_projected else z
                    if 0 <= world_z < MAP_VOXELS_H:
                        occupied[level].add((x, world_z))
    return lines, dict(occupied)


def project_visible_world_to_source(source: dict[int, set[tuple[int, int]]]) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Inverse-project AoM world floors into FFA's source picture and resolve occlusion.

    At quarter-cell precision ``source_z = world_z - level``. Multiple collision floors can occupy
    one projected pixel (interiors and hidden layers do this); the highest level is nearest the
    orthographic camera and is the only floor whose art can be visible there.
    """
    visible: dict[tuple[int, int], int] = {}
    clipped = 0
    occluded = 0
    for level, cells in source.items():
        for x, world_z in cells:
            source_z = world_z - level
            if not (0 <= x < MAP_VOXELS_W and 0 <= source_z < MAP_VOXELS_H):
                clipped += 1
                continue
            key = (x, source_z)
            previous = visible.get(key)
            if previous is None:
                visible[key] = level
            elif level > previous:
                visible[key] = level
                occluded += 1
            else:
                occluded += 1
    projected: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for cell, level in visible.items():
        projected[level].add(cell)
    return dict(projected), clipped, occluded


def subtract_occupied(source: dict[int, set[tuple[int, int]]],
                      reserved: dict[int, set[tuple[int, int]]]) -> dict[int, set[tuple[int, int]]]:
    return {level: cells - reserved.get(level, set()) for level, cells in source.items()
            if cells - reserved.get(level, set())}


def exclude_rooms(source: dict[int, set[tuple[int, int]]], rooms: set[tuple[int, int]]) \
        -> tuple[dict[int, set[tuple[int, int]]], int]:
    """Remove generated topology where a complete authored room topology owns the answer."""
    room_w = 10 * VOXELS_PER_CELL
    room_h = 8 * VOXELS_PER_CELL
    retained: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    removed = 0
    for level, cells in source.items():
        for cell in cells:
            if (cell[0] // room_w, cell[1] // room_h) in rooms:
                removed += 1
            else:
                retained[level].add(cell)
    return dict(retained), removed


def retain_anchored_components(source: dict[int, set[tuple[int, int]]], anchors: set[tuple[int, int]]) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Retain complete collision components that reach an FFA cliff/vine evidence cell."""
    retained: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    kept = rejected = 0
    for level, cells in source.items():
        for component in _components(cells):
            if component & anchors:
                retained[level].update(component)
                kept += 1
            else:
                rejected += 1
    return dict(retained), kept, rejected


def retain_evidenced_rooms(source: dict[int, set[tuple[int, int]]], evidence_rooms: set[tuple[int, int]]) \
        -> tuple[dict[int, set[tuple[int, int]]], int]:
    """Remove partial remake geometry from rooms with no FFA cliff/vine facade evidence.

    Without a facade tile, any retained boundary would create a wall for which FFA supplies no
    source art. AoM geometry is corroboration, not permission to reshape an unmarked FFA room.
    """
    room_w = 10 * VOXELS_PER_CELL
    room_h = 8 * VOXELS_PER_CELL
    retained: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    removed = 0
    for level, cells in source.items():
        by_room: dict[tuple[int, int], set[tuple[int, int]]] = collections.defaultdict(set)
        for cell in cells:
            by_room[(cell[0] // room_w, cell[1] // room_h)].add(cell)
        for room, room_cells in by_room.items():
            if room in evidence_rooms:
                retained[level].update(room_cells)
            else:
                removed += len(room_cells)
    return dict(retained), removed


def _pack_rectangles(level: int, cells: set[tuple[int, int]]) -> list[Support]:
    """Losslessly merge identical horizontal runs on consecutive rows."""
    rectangles: list[Support] = []
    if not cells:
        return rectangles
    runs_by_z: dict[int, list[tuple[int, int]]] = collections.defaultdict(list)
    for z in sorted({cell[1] for cell in cells}):
        xs = sorted(x for x, cell_z in cells if cell_z == z)
        start = previous = xs[0]
        for x in xs[1:]:
            if x != previous + 1:
                runs_by_z[z].append((start, previous + 1))
                start = x
            previous = x
        runs_by_z[z].append((start, previous + 1))

    active: dict[tuple[int, int], tuple[int, int, int, int]] = {}
    for z in range(min(runs_by_z), max(runs_by_z) + 1):
        current = set(runs_by_z.get(z, []))
        for run in list(active):
            if run not in current:
                x0, z0, x1, z1 = active.pop(run)
                rectangles.append(Support(level, ((x0, z0), (x0, z1), (x1, z1), (x1, z0))))
        for x0, x1 in sorted(current):
            key = (x0, x1)
            if key in active:
                old_x0, z0, old_x1, _ = active[key]
                active[key] = (old_x0, z0, old_x1, z + 1)
            else:
                active[key] = (x0, z, x1, z + 1)
    for x0, z0, x1, z1 in active.values():
        rectangles.append(Support(level, ((x0, z0), (x0, z1), (x1, z1), (x1, z0))))
    return rectangles


def _components(cells: set[tuple[int, int]]) -> list[set[tuple[int, int]]]:
    remaining = set(cells)
    result = []
    while remaining:
        component = {remaining.pop()}
        frontier = list(component)
        while frontier:
            x, z = frontier.pop()
            for neighbor in ((x - 1, z), (x + 1, z), (x, z - 1), (x, z + 1)):
                if neighbor in remaining:
                    remaining.remove(neighbor)
                    component.add(neighbor)
                    frontier.append(neighbor)
        result.append(component)
    return result


def _signed_twice_area(outline: list[tuple[int, int]]) -> int:
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(outline, outline[1:] + outline[:1]))


def _simplify(outline: list[tuple[int, int]]) -> tuple[tuple[int, int], ...]:
    simplified = []
    for index, point in enumerate(outline):
        previous = outline[index - 1]
        following = outline[(index + 1) % len(outline)]
        if (point[0] - previous[0]) * (following[1] - point[1]) == \
                (point[1] - previous[1]) * (following[0] - point[0]):
            continue
        simplified.append(point)
    return tuple(simplified)


def _trace_simple_component(component: set[tuple[int, int]]) -> tuple[tuple[int, int], ...] | None:
    edges = set()
    for x, z in component:
        if (x - 1, z) not in component:
            edges.add(((x, z), (x, z + 1)))
        if (x, z + 1) not in component:
            edges.add(((x, z + 1), (x + 1, z + 1)))
        if (x + 1, z) not in component:
            edges.add(((x + 1, z + 1), (x + 1, z)))
        if (x, z - 1) not in component:
            edges.add(((x + 1, z), (x, z)))

    outgoing: dict[tuple[int, int], list[tuple[int, int]]] = collections.defaultdict(list)
    incoming: dict[tuple[int, int], int] = collections.Counter()
    for start, end in edges:
        outgoing[start].append(end)
        incoming[end] += 1
    if any(len(ends) != 1 for ends in outgoing.values()) or any(count != 1 for count in incoming.values()):
        return None

    loops = []
    unvisited = set(edges)
    while unvisited:
        start, first_end = min(unvisited)
        loop = [start]
        current = start
        following = first_end
        while True:
            edge = (current, following)
            if edge not in unvisited:
                return None
            unvisited.remove(edge)
            current = following
            if current == start:
                break
            loop.append(current)
            following = outgoing[current][0]
        loops.append(loop)
    # One negative-area loop is a simple clockwise outer boundary. A second loop is a hole, which
    # the runtime format cannot encode; callers losslessly decompose that component into rectangles.
    if len(loops) != 1 or _signed_twice_area(loops[0]) >= 0:
        return None
    return _simplify(loops[0])


def pack_supports(occupied: dict[int, set[tuple[int, int]]]) -> list[Support]:
    """Pack simple room-local components and rectangle-pack every cross-room component.

    Runtime clipping stores one polygon per support name per room. A large concave component can
    enter the same room twice and produce two disconnected intersections, which that format cannot
    represent. Cross-room rectangles remain connected under clipping and still span room seams;
    same-level neighbors hide the internal partition walls.
    """
    supports = []
    for level, cells in sorted(occupied.items()):
        for component in _components(cells):
            rooms = {(x // (10 * VOXELS_PER_CELL), z // (8 * VOXELS_PER_CELL)) for x, z in component}
            outline = _trace_simple_component(component) if len(rooms) == 1 else None
            if outline is not None:
                supports.append(Support(level, outline))
            else:
                supports.extend(_pack_rectangles(level, component))
    return sorted(supports, key=lambda support: (support.level_quarters, min(p[1] for p in support.outline),
                                                 min(p[0] for p in support.outline), support.outline))


def pack_rectangles(occupied: dict[int, set[tuple[int, int]]]) -> list[Support]:
    """Compatibility name for callers/tests that only need lossless support packing."""
    rectangles = []
    for level, cells in sorted(occupied.items()):
        rectangles.extend(_pack_rectangles(level, cells))
    return rectangles


def rectangle_cells(rectangles: list[Support]) -> dict[int, set[tuple[int, int]]]:
    result: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for support in rectangles:
        min_x = min(point[0] for point in support.outline)
        max_x = max(point[0] for point in support.outline)
        min_z = min(point[1] for point in support.outline)
        max_z = max(point[1] for point in support.outline)
        points = [(x / VOXELS_PER_CELL, z / VOXELS_PER_CELL) for x, z in support.outline]
        for z in range(min_z, max_z):
            for x in range(min_x, max_x):
                if _inside_polygon((x + 0.5) / VOXELS_PER_CELL, (z + 0.5) / VOXELS_PER_CELL, points):
                    result[support.level_quarters].add((x, z))
    return dict(result)


def _coordinate(value: int) -> str:
    whole, fraction = divmod(value, VOXELS_PER_CELL)
    return str(whole) if fraction == 0 else f"{value / VOXELS_PER_CELL:g}"


def format_supports(rectangles: list[Support], wall_metatile: int = 0x51, *, closure: str = "skirts") -> list[str]:
    if closure not in ("skirts", "facades"):
        raise ValueError("support closure must be skirts or facades")
    lines = []
    for index, rectangle in enumerate(rectangles):
        level = rectangle.level_quarters / VOXELS_PER_CELL
        name = f"auto-l{rectangle.level_quarters:03d}-{index:04d}"
        points = rectangle.outline
        outline = "  ".join(f"{_coordinate(x)} {_coordinate(z)}" for x, z in points)
        lines.append(
            f"support {name} level={level:g} wall=${wall_metatile:02x} "
            f"projection=source closure={closure}  {outline}"
        )
    return lines


def selftest() -> tuple[int, int]:
    flat = Triangle((0.0, 30.0, 0.0), (0.0, 30.0, 30.0), (30.0, 30.0, 30.0), 1)
    rejected_mask = dataclasses.replace(flat, mask=8)
    slope = Triangle((0.0, 30.0, 0.0), (0.0, 60.0, 30.0), (30.0, 30.0, 30.0), 1)
    stats = CollisionStats()
    occupied = rasterize_floor_triangles([flat, rejected_mask, slope], stats)
    assert stats.triangles == 3 and stats.floor_mask == 2 and stats.accepted == 2 and stats.slopes == 1
    assert occupied[4] == {(0, 0), (0, 1), (0, 2), (0, 3), (1, 1),
                            (1, 2), (1, 3), (2, 2), (2, 3), (3, 3)}
    assert occupied[5] and occupied[6] and occupied[7]

    base = dataclasses.replace(flat, a=(0.0, 0.0, 0.0), b=(0.0, 0.0, 30.0),
                               c=(30.0, 0.0, 30.0))
    assert 0 not in rasterize_floor_triangles([base])
    assert rasterize_floor_triangles([base], include_nonpositive=True)[0]

    projected, clipped, occluded = project_visible_world_to_source({4: {(0, 4), (1, 0)}, 8: {(0, 8)}})
    assert projected == {8: {(0, 0)}} and clipped == 1 and occluded == 1

    source = {1: {(0, 0), (1, 0), (0, 1), (1, 1), (3, 1)}}
    rectangles = pack_supports(source)
    assert rectangle_cells(rectangles) == source
    assert len(rectangles) == 2

    cross_room = {4: {(39, 0), (40, 0), (41, 0)}}
    anchored, kept, rejected = retain_anchored_components(cross_room, {(39, 0)})
    assert anchored == cross_room and kept == 1 and rejected == 0
    evidenced, removed = retain_evidenced_rooms(anchored, {(0, 0)})
    assert evidenced == {4: {(39, 0)}} and removed == 2

    # A second real level at the same X/Z is valid terrain (and occurs under FFA's vines), so an
    # exact seed replaces only the same elevation rather than its whole vertical column.
    stacked = {4: {(1, 1), (2, 2)}, 8: {(1, 1)}}
    assert subtract_occupied(stacked, {4: {(1, 1)}}) == {4: {(2, 2)}, 8: {(1, 1)}}

    authored, authored_removed = exclude_rooms({4: {(39, 0), (40, 0)}, 8: {(40, 1)}}, {(1, 0)})
    assert authored == {4: {(39, 0)}} and authored_removed == 2
    return stats.accepted, stats.triangles - stats.accepted
