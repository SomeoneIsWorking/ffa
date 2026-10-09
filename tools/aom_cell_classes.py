"""AoM walkability per FFA cell, the world authority for drafting map-$00 terrain (G001).

Read from AoM's room-owned collision in the world frame (tools/aom_world_cache.py), `PER_CELL`
samples per cell edge:

- A sample is ground when its highest floor-mask surface is a GROUND_MASK ($01) triangle no
  steeper than 45 degrees. $04 is AoM's water surface; $02 is the mixed class AoM blocks only
  where steep (AomWorldGeometry::blocked_xz), and its flat parts are obstacle tops.
- A cell is walkable when at least half its samples are ground. Its level is the ground median;
  a blocked cell's level is the median of its top surfaces.
- A walkable cell's floor is its ground connected to the sample nearest its level: 4-adjacent
  samples within JOIN_STEP in height with no steep wall-mask triangle between them. Ground the
  floor does not reach (a cliff foot under a terrace) is not the cell's.
- Two adjacent cells are joined when at least JOIN_PAIRS of the sample pairs straddling their
  shared edge lie on both cells' floors, within JOIN_STEP in height, and no steep wall-mask
  triangle spanning that height crosses between them.
- A climb channel is a cell between two parallel steep CLIMB_RAIL_MASK ($10) rails one cell
  apart: AoM's ladder/vine guard rails. It joins the cell to the neighbour along the channel whose
  floor is near the rails' top.

What AoM leaves ambiguous is reported per cell: mixed ground cover, conflicting ground heights,
ground stacked over other ground, and edges with a passage narrower than JOIN_PAIRS samples.
Water ($04 on top) is always blocked, however narrow: AoM's player never walks on water.

These are drafting classes, stricter than AoM's movement step (src/app/native_world_navigation.cpp:
floor mask $07 including water, 1.0-cell step), which over the cache walks onto water and $02
caps nearly everywhere.
"""

from __future__ import annotations

import math
import statistics

ROOM_W, ROOM_H = 10, 8
GROUND_MASK = 0x1
WATER_MASK = 0x4
CLIMB_RAIL_MASK = 0x10
WALL_MASK = 0x1a
GENTLE_NORMAL_Y = 0.7071
WALKABLE_SHARE = 0.5
# Cover between these shares is mixed: the class is the majority but a reviewer should look.
CLEAR_LOW, CLEAR_HIGH = 0.25, 0.75
JOIN_STEP = 0.25
JOIN_PAIRS = 8
# A ground surface this far under the top ground is a second walkable layer (bridge, overhang).
STACKED_GAP = 1.0
CONFLICTING_SPREAD = 1.5
BODY_HEIGHT = 1.0


class AomCell:
    __slots__ = ("walkable", "level", "water", "ground_share", "ambiguity")

    def __init__(self, walkable: bool, level: float | None, water: bool, ground_share: float,
                 ambiguity: list[str]) -> None:
        self.walkable, self.level, self.water = walkable, level, water
        self.ground_share, self.ambiguity = ground_share, ambiguity


class Channel:
    __slots__ = ("cell", "axis", "low", "high")

    def __init__(self, cell: tuple[int, int], axis: str, low: float, high: float) -> None:
        self.cell, self.axis, self.low, self.high = cell, axis, low, high


def is_ground(top) -> bool:
    return top is not None and bool(top.mask & GROUND_MASK) and top.normal_y >= GENTLE_NORMAL_Y


def segments_cross(p0, p1, q0, q1) -> bool:
    def orient(a, b, c):
        return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    d1, d2 = orient(q0, q1, p0), orient(q0, q1, p1)
    d3, d4 = orient(p0, p1, q0), orient(p0, p1, q1)
    return ((d1 > 0) != (d2 > 0)) and ((d3 > 0) != (d4 > 0)) and d1 != 0 and d2 != 0 \
        and d3 != 0 and d4 != 0


def find_channels(rails) -> list[Channel]:
    """Pair steep rail triangles on parallel planes one cell apart into climb channel cells."""
    planes: dict[tuple[str, int, int], list[float]] = {}
    for triangle in rails:
        xs, ys, zs = triangle[0:9:3], triangle[1:9:3], triangle[2:9:3]
        for axis, fixed, along in (("x", xs, zs), ("z", zs, xs)):
            if max(fixed) - min(fixed) > 1e-3 or abs(fixed[0] - round(fixed[0])) > 1e-3:
                continue
            for index in range(math.floor(min(along) + 1e-3), math.ceil(max(along) - 1e-3)):
                span = planes.setdefault((axis, round(fixed[0]), index), [math.inf, -math.inf])
                span[0], span[1] = min(span[0], min(ys)), max(span[1], max(ys))
    channels = []
    for (axis, plane, index), span in sorted(planes.items()):
        other = planes.get((axis, plane + 1, index))
        if other is None:
            continue
        cell = (plane, index) if axis == "x" else (index, plane)
        channels.append(Channel(cell, "z" if axis == "x" else "x", min(span[0], other[0]),
                                max(span[1], other[1])))
    return channels


class AomWorld:
    """Cell classes, edge joins and climb channels over AoM's sampled world-frame floors.

    `tops` maps lattice samples to aom_world_cache.TopFloor; `walls` are steep wall-mask
    triangles; `rails` steep CLIMB_RAIL_MASK triangles; all in cell units.
    """

    def __init__(self, tops: dict, walls, rails, per_cell: int) -> None:
        self.tops, self.per_cell = tops, per_cell
        self.walls: dict[tuple[int, int], list] = {}
        for triangle in walls:
            xs, zs = triangle[0:9:3], triangle[2:9:3]
            for z in range(math.floor(min(zs)) - 1, math.floor(max(zs)) + 1):
                for x in range(math.floor(min(xs)) - 1, math.floor(max(xs)) + 1):
                    self.walls.setdefault((x, z), []).append(triangle)
        self.channels = find_channels(rails)
        self.channel_cells = {channel.cell: channel for channel in self.channels}
        self._cells: dict[tuple[int, int], AomCell] = {}
        self._floors: dict[tuple[int, int], frozenset] = {}
        self._joins: dict[tuple[tuple[int, int], tuple[int, int]], tuple[str | None, int]] = {}

    def samples(self, cell: tuple[int, int]):
        p = self.per_cell
        return [self.tops.get((cell[0] * p + i, cell[1] * p + j)) for j in range(p) for i in range(p)]

    def cell(self, cell: tuple[int, int]) -> AomCell:
        if cell not in self._cells:
            self._cells[cell] = self._classify(cell)
        return self._cells[cell]

    def _classify(self, cell: tuple[int, int]) -> AomCell:
        samples = self.samples(cell)
        ground = [top for top in samples if is_ground(top)]
        covered = [top for top in samples if top is not None]
        share = len(ground) / len(samples)
        water = sum(1 for top in covered if not is_ground(top) and top.mask & WATER_MASK)
        walkable = share >= WALKABLE_SHARE
        ambiguity = []
        if CLEAR_LOW < share < CLEAR_HIGH:
            ambiguity.append(f"mixed cover: {share:.0%} ground")
        if walkable:
            heights = [top.height for top in ground]
            level = statistics.median(heights)
            if max(heights) - min(heights) > CONFLICTING_SPREAD:
                ambiguity.append(f"ground heights span {round(min(heights), 2):g}..{round(max(heights), 2):g}")
            stacked = sum(1 for top in ground if any(
                below[1] & GROUND_MASK and below[2] >= GENTLE_NORMAL_Y and top.height - below[0] >= STACKED_GAP
                for below in top.below))
            if stacked * 4 >= len(samples):
                ambiguity.append(f"ground stacked over ground on {stacked} samples")
        else:
            level = statistics.median(top.height for top in covered) if covered else None
            if not covered:
                ambiguity.append("no AoM floor")
        return AomCell(walkable, level, not walkable and water * 2 >= len(samples), share, ambiguity)

    def floor(self, cell: tuple[int, int]) -> frozenset:
        """The cell's ground samples connected to its level; empty for a blocked cell."""
        if cell not in self._floors:
            self._floors[cell] = self._floor(cell)
        return self._floors[cell]

    def _floor(self, cell: tuple[int, int]) -> frozenset:
        info, p = self.cell(cell), self.per_cell
        ground = {(cell[0] * p + i, cell[1] * p + j) for j in range(p) for i in range(p)
                  if is_ground(self.tops.get((cell[0] * p + i, cell[1] * p + j)))}
        if not info.walkable or not ground:
            return frozenset()
        seed = min(ground, key=lambda sample: (abs(self.tops[sample].height - info.level), sample))
        floor, frontier = {seed}, [seed]
        while frontier:
            sample = frontier.pop()
            for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                other = (sample[0] + dx, sample[1] + dz)
                if other in ground and other not in floor and self._samples_connect(sample, other):
                    floor.add(other)
                    frontier.append(other)
        return frozenset(floor)

    def _samples_connect(self, a: tuple[int, int], b: tuple[int, int]) -> bool:
        """Ground samples a and b (both ground) are within JOIN_STEP with no wall between."""
        ta, tb = self.tops[a], self.tops[b]
        if abs(ta.height - tb.height) > JOIN_STEP:
            return False
        step = 1.0 / self.per_cell
        low = min(ta.height, tb.height)
        return not self._wall_between(((a[0] + 0.5) * step, (a[1] + 0.5) * step),
                                      ((b[0] + 0.5) * step, (b[1] + 0.5) * step), low + 1e-3, low + BODY_HEIGHT)

    def _wall_between(self, a: tuple[float, float], b: tuple[float, float], low: float, high: float) -> bool:
        for triangle in self.walls.get((math.floor(a[0]), math.floor(a[1])), []):
            ys = triangle[1:9:3]
            if max(ys) < low or min(ys) > high:
                continue
            points = [(triangle[i], triangle[i + 2]) for i in (0, 3, 6)]
            for edge in range(3):
                if segments_cross(a, b, points[edge], points[(edge + 1) % 3]):
                    return True
        return False

    def join(self, a: tuple[int, int], b: tuple[int, int]) -> tuple[str | None, int]:
        """('ground' | 'channel' | None, passable sample pairs) for 4-adjacent cells a and b."""
        key = (a, b) if a < b else (b, a)
        if key not in self._joins:
            self._joins[key] = self._join(*key)
        return self._joins[key]

    def _join(self, a: tuple[int, int], b: tuple[int, int]) -> tuple[str | None, int]:
        p = self.per_cell
        dx = b[0] - a[0]
        floor_a, floor_b = self.floor(a), self.floor(b)
        passable = 0
        for k in range(p):
            if dx:
                sa, sb = (b[0] * p - 1, a[1] * p + k), (b[0] * p, a[1] * p + k)
            else:
                sa, sb = (a[0] * p + k, b[1] * p - 1), (a[0] * p + k, b[1] * p)
            if sa in floor_a and sb in floor_b and self._samples_connect(sa, sb):
                passable += 1
        if passable >= JOIN_PAIRS:
            return "ground", passable
        for channel_cell, other in ((a, b), (b, a)):
            channel = self.channel_cells.get(channel_cell)
            if channel is not None and channel.axis == ("x" if dx else "z") and self.channel_top(channel) == other:
                return "channel", passable
        return None, passable

    def channel_top(self, channel: Channel) -> tuple[int, int] | None:
        """The neighbour along the channel whose walkable floor is nearest the rails' top."""
        x, z = channel.cell
        ends = [(x - 1, z), (x + 1, z)] if channel.axis == "x" else [(x, z - 1), (x, z + 1)]
        bottom = self.cell(channel.cell).level
        best = None
        for end in ends:
            info = self.cell(end)
            if not info.walkable or info.level is None or bottom is None or info.level < bottom + 0.5:
                continue
            if best is None or abs(info.level - channel.high) < abs(self.cell(best).level - channel.high):
                best = end
        return best
