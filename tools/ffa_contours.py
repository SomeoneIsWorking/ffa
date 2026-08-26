"""Derive relative FFA terrace levels from the connected cliff picture.

Cliff/vine cells are the projected vertical facade. Non-facade cells enclosed by that picture are
horizontal terrace components. A terrace descends through the facade cells immediately south,
south-west, or south-east of its boundary; each facade row is one cell of relative elevation.
The shortest chain to the largest boundary-connected component is the terrace's level.
"""
from __future__ import annotations

import collections
import dataclasses
import heapq
import pathlib
import re


Cell = tuple[int, int]


@dataclasses.dataclass(frozen=True)
class ContourResult:
    labels: tuple[tuple[int, ...], ...]
    components: tuple[frozenset[Cell], ...]
    levels: tuple[int, ...]
    base_component: int
    edges: tuple[tuple[int, int, int], ...]
    wall_cells: int


def load_wall_metatiles(path: pathlib.Path) -> set[int]:
    """Read facade classes from the shared runtime table; baked shadows are horizontal art."""
    pattern = re.compile(
        r"FFA_OUTDOOR_METATILE\((0x[0-9a-fA-F]+),\s*(kCliff(?:Wall|CornerW|CornerE))\)"
    )
    result = {int(match.group(1), 16) for match in pattern.finditer(path.read_text(encoding="utf-8"))}
    if not result:
        raise ValueError(f"read no cliff facade metatiles from {path}")
    return result


def label_components(grid: list[list[int]], wall_metatiles: set[int]) \
        -> tuple[list[list[int]], list[set[Cell]]]:
    if not grid or not grid[0] or any(len(row) != len(grid[0]) for row in grid):
        raise ValueError("contour grid must be non-empty and rectangular")
    width, height = len(grid[0]), len(grid)
    labels = [[-1] * width for _ in range(height)]
    components: list[set[Cell]] = []
    for z in range(height):
        for x in range(width):
            if labels[z][x] >= 0 or grid[z][x] in wall_metatiles:
                continue
            component_id = len(components)
            component = {(x, z)}
            labels[z][x] = component_id
            pending = [(x, z)]
            while pending:
                px, pz = pending.pop()
                for nx, nz in ((px - 1, pz), (px + 1, pz), (px, pz - 1), (px, pz + 1)):
                    if not (0 <= nx < width and 0 <= nz < height):
                        continue
                    if labels[nz][nx] >= 0 or grid[nz][nx] in wall_metatiles:
                        continue
                    labels[nz][nx] = component_id
                    component.add((nx, nz))
                    pending.append((nx, nz))
            components.append(component)
    if not components:
        raise ValueError("contour grid contains no horizontal component")
    return labels, components


def contour_edges(grid: list[list[int]], labels: list[list[int]], components: list[set[Cell]],
                  wall_metatiles: set[int]) -> dict[tuple[int, int], int]:
    """Immediate high->low constraints, with diagonal seeds accounting for one-cell corners."""
    width, height = len(grid[0]), len(grid)
    edges: dict[tuple[int, int], int] = {}
    for high, component in enumerate(components):
        seeds = set()
        for x, z in component:
            for dx in (-1, 0, 1):
                nx, nz = x + dx, z + 1
                if 0 <= nx < width and nz < height and grid[nz][nx] in wall_metatiles:
                    seeds.add((nx, nz))
        for x, start_z in seeds:
            z = start_z
            while z < height and grid[z][x] in wall_metatiles:
                z += 1
            if z >= height:
                continue
            low = labels[z][x]
            if low < 0 or low == high:
                continue
            depth = z - start_z
            key = high, low
            edges[key] = min(edges.get(key, depth), depth)
    return edges


def boundary_base(components: list[set[Cell]], width: int, height: int) -> int:
    candidates = [
        (len(component), index)
        for index, component in enumerate(components)
        if any(x == 0 or z == 0 or x == width - 1 or z == height - 1 for x, z in component)
    ]
    if not candidates:
        raise ValueError("no horizontal component reaches the map boundary")
    return max(candidates)[1]


def shortest_levels(component_count: int, base: int, edges: dict[tuple[int, int], int]) -> list[int]:
    reverse: dict[int, list[tuple[int, int]]] = collections.defaultdict(list)
    for (high, low), depth in edges.items():
        reverse[low].append((high, depth))
    unreachable = component_count + sum(edges.values()) + 1
    levels = [unreachable] * component_count
    levels[base] = 0
    pending = [(0, base)]
    while pending:
        level, low = heapq.heappop(pending)
        if level != levels[low]:
            continue
        for high, depth in reverse[low]:
            candidate = level + depth
            if candidate < levels[high]:
                levels[high] = candidate
                heapq.heappush(pending, (candidate, high))
    missing = [index for index, level in enumerate(levels) if level == unreachable]
    if missing:
        raise ValueError(f"{len(missing)} contour component(s) have no descending path to base: {missing}")
    return levels


def derive_contours(grid: list[list[int]], wall_metatiles: set[int]) -> ContourResult:
    labels, components = label_components(grid, wall_metatiles)
    base = boundary_base(components, len(grid[0]), len(grid))
    # The boundary component wraps around both sides of isolated facades. Scans originating from it
    # therefore do not mean "base is above this terrace"; only elevated-component descents carry a
    # height candidate.
    edges = {key: depth for key, depth in contour_edges(
        grid, labels, components, wall_metatiles).items() if key[0] != base}
    levels = shortest_levels(len(components), base, edges)
    return ContourResult(
        labels=tuple(tuple(row) for row in labels),
        components=tuple(frozenset(component) for component in components),
        levels=tuple(levels),
        base_component=base,
        edges=tuple((high, low, depth) for (high, low), depth in sorted(edges.items())),
        wall_cells=sum(tile in wall_metatiles for row in grid for tile in row),
    )


def selftest() -> None:
    # Three islands projected into one facade: the lower shelves are four and five rows above the
    # base, while the top is two/one rows above those shelves. This is room (7,4)'s topology without
    # copying its ROM bytes or expected output into production code.
    picture = [list("############") for _ in range(12)]
    for z in (1, 2):
        for x in range(2, 7):
            picture[z][x] = "."
    for z in (5, 6):
        for x in range(1, 4):
            picture[z][x] = "."
    for z in (4, 5):
        for x in range(6, 8):
            picture[z][x] = "."
    picture[11] = list("............")
    grid = [[1 if cell == "#" else 0 for cell in row] for row in picture]
    result = derive_contours(grid, {1})
    measured = sorted((len(component), result.levels[index])
                      for index, component in enumerate(result.components) if index != result.base_component)
    assert measured == [(4, 5), (6, 4), (10, 6)], measured
    assert result.wall_cells == 112
