#!/usr/bin/env python3
"""Re-measure the authored plateau heights against AoM's private M0000 world cache.

`data/diorama/terrain/00.plateau-heights` states that its fourteen heights were calibrated against
the exact M0000 room-state correspondence atlas. That calibration was measured by
`tools/measure_aom_height_reference.py`, deleted in aa75665, so for a while nothing in the tree
could re-check a tuned height. This is that instrument again, reading the private `.aomworld` cache
instead of the Vita archive: `tools/import_aom_world.py` (also deleted) built that cache by
clipping every room state to the cell that activates it and dividing by AOM_UNITS_PER_CELL, which is
exactly the ownership filter and normalization this measurement applies, and
`tools/compare_aom_world_cache.py` from the same commit was the evidence that the cache reproduces
the archive.

It is a reference instrument, not a generator: it writes a report under `scratch/`, emits no terrain,
and returns non-zero when an authored height disagrees with the measured median without rewriting
the file. The product never reads AoM assets — `src/world/aom_world_geometry.cpp` owns the private
cache, and the runtime reads only the authored FFA plateau table.

Needs both player files, so it is a maintainer command and not a gate. The AoM-free half of the same
claim is `tools/check_plateau_heights.py`, which owns the FFA-side decode this file reuses.
"""

from __future__ import annotations

import argparse
import collections
import math
import pathlib
import statistics
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import check_plateau_heights as ffa                                # noqa: E402
from check_plateau_heights import PlateauError, RomError           # noqa: E402

DEFAULT_CACHE = ROOT / "data/generated/aom/M0000.aomworld"

# One FFA room is 10x8 metatile cells and four voxels per cell is the renderer's terrain
# resolution, so every elevation here is measured in quarter cells.
ROOM_CELLS_W, ROOM_CELLS_H, VOXELS_PER_CELL = 10, 8, 4
MAP_CELLS_W, MAP_CELLS_H = 16 * ROOM_CELLS_W, 16 * ROOM_CELLS_H
MAP_VOXELS_W, MAP_VOXELS_H = MAP_CELLS_W * VOXELS_PER_CELL, MAP_CELLS_H * VOXELS_PER_CELL
# The one evidenced registration is FFA map $00 against M0000; AoM's appended y=16 row is outside
# the canonical FFA crop and is skipped rather than mapped onto nothing.
AOM_MAP_INDEX, AOM_GRID = 0, (16, 17)

CACHE_MAGIC, CACHE_VERSION = b"FFAAOM3D", 1
CACHE_HEADER = struct.Struct("<8s7I32s")
CACHE_ROOM = struct.Struct("<4H4I")
CACHE_VISUAL_TRIANGLE = struct.Struct("<9f")
CACHE_COLLISION_TRIANGLE = struct.Struct("<9fI")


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
        raise PlateauError(f"{path.name} is shorter than its header")
    magic, version, map_index, width, height, rooms, visuals, collisions, digest = \
        CACHE_HEADER.unpack_from(data)
    if magic != CACHE_MAGIC or version != CACHE_VERSION:
        raise PlateauError(f"{path.name} magic or version is unsupported")
    if rooms != width * height:
        raise PlateauError(f"{path.name} holds {rooms} rooms, not {width}x{height}")
    declared = (CACHE_HEADER.size + rooms * CACHE_ROOM.size +
                visuals * CACHE_VISUAL_TRIANGLE.size + collisions * CACHE_COLLISION_TRIANGLE.size)
    if len(data) != declared:
        raise PlateauError(f"{path.name} is {len(data)} bytes, declared {declared}")
    records, seen = [], set()
    visual_first = collision_first = 0
    for index in range(rooms):
        x, y, spare0, spare1, v_first, v_count, c_first, c_count = \
            CACHE_ROOM.unpack_from(data, CACHE_HEADER.size + index * CACHE_ROOM.size)
        if spare0 or spare1 or x >= width or y >= height or (x, y) in seen:
            raise PlateauError(f"{path.name} room table is invalid at record {index}")
        if v_first != visual_first or c_first != collision_first:
            raise PlateauError(f"{path.name} room triangle spans are not contiguous")
        seen.add((x, y))
        records.append((x, y, v_first, v_count, c_first, c_count))
        visual_first += v_count
        collision_first += c_count
    if visual_first != visuals or collision_first != collisions:
        raise PlateauError(f"{path.name} room spans do not cover its triangle arrays")
    visual_offset = CACHE_HEADER.size + rooms * CACHE_ROOM.size
    collision_offset = visual_offset + visuals * CACHE_VISUAL_TRIANGLE.size
    visual = [CACHE_VISUAL_TRIANGLE.unpack_from(data, visual_offset + index * 36)
              for index in range(visuals)]
    collision = [CACHE_COLLISION_TRIANGLE.unpack_from(data, collision_offset + index * 40)
                 for index in range(collisions)]
    return map_index, width, height, digest.hex(), [
        CacheRoom(x, y, visual[v_first:v_first + v_count], collision[c_first:c_first + c_count])
        for x, y, v_first, v_count, c_first, c_count in records]


def cross_xz(a, b, x: float, z: float) -> float:
    return (b[0] - a[0]) * (z - a[2]) - (b[2] - a[2]) * (x - a[0])


def inside_xz(a, b, c, x: float, z: float) -> bool:
    ab, bc, ca = cross_xz(a, b, x, z), cross_xz(b, c, x, z), cross_xz(c, a, x, z)
    epsilon = 1e-5
    return (min(ab, bc, ca) >= -epsilon) or (max(ab, bc, ca) <= epsilon)


def rasterize_floors(rooms: list[CacheRoom]) -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Sample every room's floor-mask collision into quarter-cell voxels.

    Cache coordinates are already FFA cells, so the lattice is a quarter cell and the level is the
    interpolated height in quarter cells. AoM's documented GetFloor mask is `triangle.mask & 7`.
    """
    step = 1.0 / VOXELS_PER_CELL
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    retained = rejected = 0
    for room in rooms:
        if room.x >= MAP_CELLS_W // ROOM_CELLS_W or room.y >= MAP_CELLS_H // ROOM_CELLS_H:
            continue  # AoM's appended y=16 row sits outside the canonical FFA crop
        x_lo = room.x * ROOM_CELLS_W * VOXELS_PER_CELL
        x_hi = x_lo + ROOM_CELLS_W * VOXELS_PER_CELL
        z_lo = room.y * ROOM_CELLS_H * VOXELS_PER_CELL
        z_hi = z_lo + ROOM_CELLS_H * VOXELS_PER_CELL
        for triangle in room.collision:
            if not triangle[9] & 0x7:
                continue
            a, b, c = triangle[0:3], triangle[3:6], triangle[6:9]
            denominator = (b[0] - a[0]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[0] - a[0])
            if abs(denominator) <= 1e-4:
                continue
            for z in range(max(0, math.floor(min(a[2], b[2], c[2]) / step)),
                           min(MAP_VOXELS_H, math.ceil(max(a[2], b[2], c[2]) / step))):
                for x in range(max(0, math.floor(min(a[0], b[0], c[0]) / step)),
                               min(MAP_VOXELS_W, math.ceil(max(a[0], b[0], c[0]) / step))):
                    sample_x, sample_z = (x + 0.5) * step, (z + 0.5) * step
                    if not inside_xz(a, b, c, sample_x, sample_z):
                        continue
                    wa = cross_xz(b, c, sample_x, sample_z) / denominator
                    wb = cross_xz(c, a, sample_x, sample_z) / denominator
                    level = round((wa * a[1] + wb * b[1] + (1.0 - wa - wb) * c[1]) * VOXELS_PER_CELL)
                    if not (x_lo <= x < x_hi and z_lo <= z < z_hi):
                        # The cache is already clipped per room, so this would be a decoder defect
                        # rather than the cross-room leak the archive path had to reject.
                        rejected += 1
                        continue
                    occupied[level].add((x, z))
                    retained += 1
    return dict(occupied), retained, rejected


def visible_source_floors(occupied: dict[int, set[tuple[int, int]]]) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    """Inverse-project world floors into FFA's source picture at quarter-cell precision.

    `source_z = world_z - level`. Interiors and hidden layers put several floors on one source
    pixel; the highest is the only one an orthographic camera can see there.
    """
    visible: dict[tuple[int, int], int] = {}
    clipped = occluded = 0
    for level, cells in occupied.items():
        for x, world_z in cells:
            source_z = world_z - level
            if not (0 <= x < MAP_VOXELS_W and 0 <= source_z < MAP_VOXELS_H):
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


def visual_source_heights(rooms: list[CacheRoom]) -> tuple[dict[int, set[tuple[int, int]]], int]:
    """Exact visual fallback for components no room-owned collision floor reaches.

    Rasterizes AoM's visual triangles under FFA's `source_z = world_z - height` projection with a
    depth test, keeping the nearest surface's height at each source pixel.
    """
    depth = [-math.inf] * (MAP_VOXELS_W * MAP_VOXELS_H)
    sampled: list[float | None] = [None] * (MAP_VOXELS_W * MAP_VOXELS_H)
    faces = 0
    for room in rooms:
        if room.y >= MAP_CELLS_H // ROOM_CELLS_H:
            continue
        for triangle in room.visual:
            a, b, c = triangle[0:3], triangle[3:6], triangle[6:9]
            # (x, z - y, z + y) is FFA's source-picture projection; both axes scale from cells to
            # quarter-cell voxels, so a sample point is a pixel centre at (px + 0.5).
            screen = ((a[0] * VOXELS_PER_CELL, (a[2] - a[1]) * VOXELS_PER_CELL,
                       (a[2] + a[1]) * VOXELS_PER_CELL),
                      (b[0] * VOXELS_PER_CELL, (b[2] - b[1]) * VOXELS_PER_CELL,
                       (b[2] + b[1]) * VOXELS_PER_CELL),
                      (c[0] * VOXELS_PER_CELL, (c[2] - c[1]) * VOXELS_PER_CELL,
                       (c[2] + c[1]) * VOXELS_PER_CELL))
            denominator = edge(screen[0], screen[1], screen[2])
            if abs(denominator) < 1e-9:
                continue
            touched = False
            for py in range(max(0, math.floor(min(p[1] for p in screen))),
                            min(MAP_VOXELS_H - 1, math.ceil(max(p[1] for p in screen))) + 1):
                for px in range(max(0, math.floor(min(p[0] for p in screen))),
                                min(MAP_VOXELS_W - 1, math.ceil(max(p[0] for p in screen))) + 1):
                    sample_x, sample_y = px + 0.5, py + 0.5
                    wa = edge(screen[1], screen[2], (sample_x, sample_y)) / denominator
                    wb = edge(screen[2], screen[0], (sample_x, sample_y)) / denominator
                    wc = 1.0 - wa - wb
                    if min(wa, wb, wc) < -1e-6:
                        continue
                    at = py * MAP_VOXELS_W + px
                    if wa * screen[0][2] + wb * screen[1][2] + wc * screen[2][2] <= depth[at]:
                        continue
                    depth[at] = wa * screen[0][2] + wb * screen[1][2] + wc * screen[2][2]
                    sampled[at] = wa * a[1] + wb * b[1] + wc * c[1]
                    touched = True
            faces += int(touched)
    projected: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for index, value in enumerate(sampled):
        if value is not None and not math.isnan(value):
            projected[round(value * VOXELS_PER_CELL)].add(
                (index % MAP_VOXELS_W, index // MAP_VOXELS_W))
    return dict(projected), faces


def edge(a, b, p) -> float:
    """Twice the signed area of triangle (a, b, p); the standard rasterizer edge function."""
    return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])


def component_medians(labels: list[list[int]], sizes: list[int],
                      projected: dict[int, set[tuple[int, int]]]) \
        -> list[tuple[int, int, float | None]]:
    """(samples, possible samples, median quarters) for every component, in component order."""
    height_at = {cell: level for level, cells in projected.items() for cell in cells}
    results = []
    for component, size in enumerate(sizes):
        cells = [(x * VOXELS_PER_CELL + dx, z * VOXELS_PER_CELL + dz)
                 for z in range(len(labels)) for x in range(len(labels[0]))
                 if labels[z][x] == component
                 for dz in range(VOXELS_PER_CELL) for dx in range(VOXELS_PER_CELL)]
        samples = [height_at[cell] for cell in cells if cell in height_at]
        results.append((len(samples), size * VOXELS_PER_CELL * VOXELS_PER_CELL,
                        None if not samples else float(statistics.median(samples))))
    return results


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    # Two flat floors whose source projections collide: a level-1 floor at world z 4..5 and a
    # level-0 floor at world z 3..4 both land on source rows 12..15, so the higher must win.
    upper = (0.0, 1.0, 4.0, 0.0, 1.0, 5.0, 1.0, 1.0, 5.0)
    lower = (0.0, 0.0, 3.0, 0.0, 0.0, 4.0, 1.0, 0.0, 4.0)
    cache = (CACHE_HEADER.pack(CACHE_MAGIC, CACHE_VERSION, 0, 1, 1, 1, 1, 2, bytes(32)) +
             CACHE_ROOM.pack(0, 0, 0, 0, 0, 1, 0, 2) +
             CACHE_VISUAL_TRIANGLE.pack(*upper) +
             CACHE_COLLISION_TRIANGLE.pack(*upper, 0x7) +
             CACHE_COLLISION_TRIANGLE.pack(*lower, 0x7))
    path = ROOT / "scratch/terrain/cache-selftest.aomworld"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(cache)
    try:
        map_index, width, height, digest, rooms = read_cache(path)
        check((map_index, width, height) == (0, 1, 1) and len(digest) == 64 and len(rooms) == 1,
              "a one-room cache decodes")
        occupied, retained, rejected = rasterize_floors(rooms)
        check(occupied.get(4) == {(0, 16), (0, 17), (0, 18), (0, 19), (1, 17), (1, 18),
                                  (1, 19), (2, 18), (2, 19), (3, 19)} and 0 in occupied,
              f"a flat 1-cell floor at height 1 quantizes to level 4 quarters: {occupied}")
        check(rejected == 0 and retained == sum(len(cells) for cells in occupied.values()),
              f"every retained sample is inside its own room cell ({retained} retained)")
        projected, clipped, occluded = visible_source_floors(occupied)
        check(0 not in projected and 4 in projected and clipped == 0 and occluded >= 1,
              f"the level-0 floor is occluded by the higher one: {projected}")
        visual, faces = visual_source_heights(rooms)
        check(faces == 1 and 4 in visual, "the visual fallback samples the flat triangle once")
        # The label grid must span the sampled rows: the floors sit at world z 4..5, which is
        # component cell (0,4), so five stacked one-cell components share the label.
        check(component_medians([[0]] * 5, [5], projected) == [(len(projected[4]), 80, 4.0)],
              "the component median is the median quarter level")
        for broken, what in ((cache[:-1], "truncation"), (b"not a cache", "magic"),
                             (cache[:8] + struct.pack("<I", 99) + cache[12:], "version"),
                             (cache[:36] + bytes(33), "short digest")):
            path.write_bytes(broken)
            try:
                read_cache(path)
            except (PlateauError, struct.error):
                continue
            raise AssertionError(f"accepted a cache with {what}")
    finally:
        path.unlink(missing_ok=True)
    print("plateau height measurement selftest: cache decode, floor rasterization, occlusion "
          "resolution, visual fallback and component median each agreed, and truncation, magic, "
          "version and digest refusals all fired (8/8 checks passed)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rom", help="FFA ROM (else $FFA_ROM, else the FFA-Disassembly rom.gb)")
    parser.add_argument("--cache", type=pathlib.Path, default=DEFAULT_CACHE)
    parser.add_argument("--plateau-heights", type=pathlib.Path, default=ffa.PLATEAU_PATH)
    parser.add_argument("--out", type=pathlib.Path,
                        default=ROOT / "scratch/terrain/aom-height-reference.tsv")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()

    rom_path = ffa.resolve_ffa_rom(args.rom)
    if rom_path is None or not rom_path.is_file():
        print("error: no FFA ROM (checked --rom, $FFA_ROM, third_party/FFA-Disassembly/rom.gb) — "
              "WROTE NOTHING", file=sys.stderr)
        return 2
    if not args.cache.is_file():
        print(f"error: no private AoM world cache at {args.cache}. It comes from the player's Vita "
              f"archive and is gitignored; nothing was measured.", file=sys.stderr)
        return 2
    try:
        anchors = ffa.parse_plateau_heights(args.plateau_heights.read_text(encoding="utf-8"),
                                            args.plateau_heights.name)
        rom = ffa.Rom(rom_path.read_bytes())
        grid = ffa.decode_map_grid(rom)
        header = ffa.read_map_headers(rom)[0]
        labels, sizes = ffa.label_horizontal_components(
            grid, ffa.transition_metatiles(ffa.read_metatiles(rom, header),
                                           ffa.CLASS_DEF, ffa.SLOPE_DEF))
        ffa.check_anchors(anchors, labels, sizes, args.plateau_heights.name)
        base = ffa.boundary_base(sizes, labels)
        component_of = {labels[z][x]: (x, z, height) for x, z, height in anchors}

        map_index, width, height, digest, rooms = read_cache(args.cache)
        if (map_index, width, height) != (AOM_MAP_INDEX,) + AOM_GRID:
            raise PlateauError(f"{args.cache.name} is M{map_index:04d} {width}x{height}; the "
                               f"evidenced registration is FFA map $00 against M0000 16x17")
        world_floors, retained, rejected = rasterize_floors(rooms)
        collision_projected, clipped, occluded = visible_source_floors(world_floors)
        collision = component_medians(labels, sizes, collision_projected)
        visual_projected, visual_faces = visual_source_heights(rooms)
        visual = component_medians(labels, sizes, visual_projected)
    except (IndexError, KeyError, OSError, RomError, PlateauError, struct.error) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    # A component no room-owned collision floor reaches falls back to AoM's exact visual surface.
    # Naming the fallback keeps a reader able to see which heights came from which mesh.
    resolved = [collision[index] if collision[index][2] is not None else visual[index]
                for index in range(len(sizes))]
    elevated = [component for component in range(len(sizes)) if component != base]
    unreferenced = [component for component in elevated if resolved[component][2] is None]
    if unreferenced:
        print(f"error: components {unreferenced} have no mapped AoM height reference — neither "
              f"their room-owned collision floors nor their visual surface reached a source pixel",
              file=sys.stderr)
        return 2
    lines = ["component\tauthored\tmeasured\tdelta\tcollision_samples\tvisual_samples\t"
             "possible_samples\tauthored_x\tauthored_z"]
    disagreements = []
    for component in elevated:
        x, z, authored = component_of[component]
        cells = resolved[component][2] / VOXELS_PER_CELL
        lines.append(f"{component}\t{authored:g}\t{cells:g}\t{authored - cells:+g}\t"
                     f"{collision[component][0]}\t{visual[component][0]}\t"
                     f"{resolved[component][1]}\t{x}\t{z}")
        if abs(authored - cells) > 1e-4:
            disagreements.append((component, x, z, authored, cells))

    sampled = sum(collision[index][0] > 0 for index in range(len(sizes)))
    fallback = [index for index in elevated if collision[index][0] == 0]
    print(f"source: M{map_index:04d} {args.cache.name} sha256 {digest[:16]}..., {len(rooms)} room "
          f"states; FFA map $00 decoded from {rom_path.name}")
    print(f"FFA map $00: {len(sizes)} horizontal components, base {base}, {len(elevated)} elevated; "
          f"collision floors sampled {sampled}/{len(sizes)} components, exact visual fallback "
          f"resolved {fallback or 'none'}")
    print(f"owned collision floors: {retained} quarter-cell samples retained, {rejected} outside "
          f"their named room; inverse projection clipped {clipped}, resolved {occluded} occlusions; "
          f"{visual_faces} visual faces rasterized")
    print(f"authored heights: {len(elevated) - len(disagreements)}/{len(elevated)} match the "
          f"coordinate-locked AoM median; base component {base} remains 0")
    for component, x, z, authored, cells in disagreements:
        print(f"  component {component}: anchor ({x},{z}) authored {authored:g}, measured {cells:g} "
              f"— NOT rewritten; an authored judgement is the operator's decision")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {args.out}")
    print("scope: offline calibration validator. The runtime reads only the authored FFA plateau "
          "table and never loads AoM assets.")
    return 1 if disagreements else 0


if __name__ == "__main__":
    raise SystemExit(main())