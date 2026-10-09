"""Draft one room's levels and climbs from AoM's walkability, joins and heights.

Pure: no ROM, cache or files. `tools/room_draft.py` gathers the inputs from tools/aom_cell_classes.py
and the authored neighbours, and checks the result.

The rules, in the order they are applied:

1. Walkable cells start at AoM's ground median rounded to a whole cell; a cell AoM joins to an
   already-authored neighbour across the seam is pinned to that neighbour's level. Joined cells
   with the same start level form a patch.
2. Patches merge across AoM-joined edges (taking the union's best level) while that costs no more
   than the climbs it saves: a cell costs |level - AoM| plus OVER_TOLERANCE_PENALTY times what
   exceeds the compare tolerance, and each joined edge left between levels costs RAMP_EDGE_COST,
   or CLIMB_CHANNEL_EDGE_COST on an AoM ladder/vine channel. Patches never merge across an edge
   AoM does not join, and patches pinned to different levels never merge.
3. Walkable cells AoM does not join must not meet on one level unless AoM joins them some other
   way inside the room; a patch that would is moved one level and the edge is listed for review.
   A patch never takes the level of an authored neighbour cell AoM does not join it to.
4. Every joined edge left between two levels gets a one-edge climb, centre to centre, with
   CLIMB_HALF_WIDTH so its corridor stays inside its two cells.
5. Every blocked cell takes AoM's surface rounded to a half cell, moved by half cells (water down
   first, everything else up first) until no walkable neighbour shares its level (across an
   authored seam, any cell its own room's movement reaches counts), and off both levels of any
   authored neighbour's climb that reaches it.

Only what AoM leaves ambiguous is listed for review. Levels never touch an unauthored neighbour;
the edge cells it must agree with are recorded so that room's own draft is constrained in turn.
"""

from __future__ import annotations

import math
import pathlib
import statistics
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from aom_room_reference import TOLERANCE                                # noqa: E402

ROOM_W, ROOM_H = 10, 8
WALK_QUANTUM = 1.0
BLOCK_QUANTUM = 0.5
# Corridor radius is half-width + 1/16 = 0.40625 < 0.5, so a centre-to-centre climb touches only
# its own two cells; it is the half-width the vine climbs already use.
CLIMB_HALF_WIDTH = 0.34
RAMP_EDGE_COST = 1.0
CLIMB_CHANNEL_EDGE_COST = 0.25
# A two-cell-wide path keeps a one-level AoM step as two climbs rather than leaving both cells
# 0.75 off; a single noisy cell still joins its neighbours.
OVER_TOLERANCE_PENALTY = 3.0

NEIGHBOURS = ((1, 0), (-1, 0), (0, 1), (0, -1))


def snap(value: float, quantum: float) -> float:
    """Round half up onto the quantum lattice (0.25 -> 0, 0.75 -> 1 for whole cells)."""
    return math.floor(value / quantum + 0.5) * quantum + 0.0


def inside(cell: tuple[int, int]) -> bool:
    return 0 <= cell[0] < ROOM_W and 0 <= cell[1] < ROOM_H


def fmt_level(level: float) -> str:
    return f"{level:g}"


def edge(a: tuple[int, int], b: tuple[int, int]) -> tuple[tuple[int, int], tuple[int, int]]:
    return (a, b) if a < b else (b, a)


class SeamCell:
    """The cell across a seam: AoM's walkability and join with the room's edge cell, its level
    when that room is authored, and whether its own room's movement reaches it."""

    __slots__ = ("walkable", "joined", "level", "authored", "reached")

    def __init__(self, walkable: bool, joined: bool, level: float | None, authored: bool,
                 reached: bool | None = None) -> None:
        self.walkable, self.joined, self.level, self.authored = walkable, joined, level, authored
        self.reached = walkable if reached is None else reached


class RoomInputs:
    """`walkable`/`water` are 8x10 grids and `aom` holds AoM levels (or None); `joins` maps an
    in-room edge (sorted cell pair) AoM joins to 'ground' or 'channel'; `seams` maps room-local
    cells just outside the room to their SeamCell; `reaches` maps room cells an authored
    neighbour's climb corridor reaches to its two levels; `ambiguity` lists what AoM leaves
    unclear per cell."""

    __slots__ = ("walkable", "water", "aom", "joins", "seams", "reaches", "ambiguity")

    def __init__(self, walkable, water, aom, joins, seams=None, reaches=None, ambiguity=None) -> None:
        self.walkable, self.water, self.aom, self.joins = walkable, water, aom, joins
        self.seams: dict[tuple[int, int], SeamCell] = seams or {}
        self.reaches: dict[tuple[int, int], set[float]] = reaches or {}
        self.ambiguity: dict[tuple[int, int], list[str]] = ambiguity or {}

    def is_walkable(self, cell: tuple[int, int]) -> bool:
        return self.walkable[cell[1]][cell[0]]

    def median(self, cell: tuple[int, int]) -> float | None:
        return self.aom[cell[1]][cell[0]]

    def joined(self, a: tuple[int, int], b: tuple[int, int]) -> str | None:
        return self.joins.get(edge(a, b))


class Climb:
    __slots__ = ("low", "high", "bottom", "top", "kind")

    def __init__(self, low: tuple[int, int], high: tuple[int, int], bottom: float, top: float,
                 kind: str) -> None:
        self.low, self.high, self.bottom, self.top, self.kind = low, high, bottom, top, kind

    def record(self) -> str:
        x0, z0 = self.low[0] + 0.5, self.low[1] + 0.5
        x1, z1 = self.high[0] + 0.5, self.high[1] + 0.5
        path = f"{x0:g} {z0:g}  {x1:g} {z1:g}"
        return (f"climb {path}   {path}   {fmt_level(self.bottom)} {fmt_level(self.top)}  "
                f"{CLIMB_HALF_WIDTH:g}")


class Flag:
    """A cell AoM leaves ambiguous, or a decision it forced; `cell` is room-local."""

    __slots__ = ("cell", "kind", "text")

    def __init__(self, cell: tuple[int, int], kind: str, text: str) -> None:
        self.cell, self.kind, self.text = cell, kind, text

    def line(self) -> str:
        return f"({self.cell[0]},{self.cell[1]}) {self.kind}: {self.text}"


class Draft:
    __slots__ = ("levels", "blocked", "climbs", "flags", "decisions", "seam_notes")

    def __init__(self, blocked: list[list[bool]]) -> None:
        self.levels: list[list[float | None]] = [[None] * ROOM_W for _ in range(ROOM_H)]
        self.blocked = blocked
        self.climbs: list[Climb] = []
        self.flags: list[Flag] = []
        self.decisions: list[str] = []
        self.seam_notes: list[str] = []

    def level(self, cell: tuple[int, int]) -> float | None:
        return self.levels[cell[1]][cell[0]]

    def level_rows(self) -> list[str]:
        """Rows of level tokens; `x` keeps a blocked cell's floor off the walkable ground."""
        return [f"level-row {z}  " + " ".join(
                    "." if level is None else ("x" if self.blocked[z][x] else "") + fmt_level(level)
                    for x, level in enumerate(row))
                for z, row in enumerate(self.levels)]


class Patch:
    __slots__ = ("cells", "pin", "level")

    def __init__(self, cells: set[tuple[int, int]], pin: float | None) -> None:
        self.cells, self.pin, self.level = cells, pin, None


def seam_neighbours(cell: tuple[int, int]):
    for dx, dz in NEIGHBOURS:
        other = (cell[0] + dx, cell[1] + dz)
        if not inside(other):
            yield other


def room_neighbours(cell: tuple[int, int]):
    for dx, dz in NEIGHBOURS:
        other = (cell[0] + dx, cell[1] + dz)
        if inside(other):
            yield other


def patch_cost(inputs: RoomInputs, cells, level: float | None) -> float:
    if level is None:
        return 0.0
    total = 0.0
    for cell in cells:
        if inputs.median(cell) is not None:
            off = abs(level - inputs.median(cell))
            total += off + OVER_TOLERANCE_PENALTY * max(0.0, off - TOLERANCE)
    return total


def best_level(inputs: RoomInputs, cells, forbidden: set[float]) -> float | None:
    """The whole level nearest the cells' AoM median that is not forbidden."""
    medians = [inputs.median(c) for c in cells if inputs.median(c) is not None]
    if not medians:
        return None
    centre = snap(statistics.median(medians), WALK_QUANTUM)
    allowed = [centre + step * WALK_QUANTUM for step in range(-8, 9)
               if centre + step * WALK_QUANTUM not in forbidden]
    if not allowed:
        return centre
    return min(allowed, key=lambda value: (round(patch_cost(inputs, cells, value), 9),
                                           abs(value - centre), -value))


def edge_cost(inputs: RoomInputs, a: Patch, b: Patch) -> float:
    total = 0.0
    for cell in a.cells:
        for other in room_neighbours(cell):
            if other in b.cells:
                kind = inputs.joined(cell, other)
                if kind == "channel":
                    total += CLIMB_CHANNEL_EDGE_COST
                elif kind == "ground":
                    total += RAMP_EDGE_COST
    return total


def seam_constraints(inputs: RoomInputs, draft: Draft):
    """Per walkable edge cell: authored levels AoM joins it to, and authored levels it must avoid."""
    pins: dict[tuple[int, int], set[float]] = {}
    forbidden: dict[tuple[int, int], set[float]] = {}
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            cell = (x, z)
            if not inputs.is_walkable(cell):
                continue
            for other in seam_neighbours(cell):
                seam = inputs.seams.get(other)
                if seam is None or not seam.authored:
                    continue
                if seam.level is None:
                    if seam.joined:
                        draft.flags.append(Flag(cell, "seam-no-floor",
                                                f"AoM walks to ({other[0]},{other[1]}) across the "
                                                f"seam but the authored neighbour has no floor there"))
                elif seam.joined:
                    pins.setdefault(cell, set()).add(seam.level)
                else:
                    forbidden.setdefault(cell, set()).add(seam.level)
    return pins, forbidden


def patch_forbidden(cells, forbidden) -> set[float]:
    return set().union(*(forbidden.get(c, set()) for c in cells))


def initial_patches(inputs: RoomInputs, draft: Draft, pins, forbidden) -> list[Patch]:
    start: dict[tuple[int, int], float | None] = {}
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            cell = (x, z)
            if not inputs.is_walkable(cell):
                continue
            if cell in pins:
                levels = sorted(pins[cell])
                if len(levels) > 1:
                    draft.flags.append(Flag(cell, "seam-conflict",
                                            "authored neighbours meet this corner at levels "
                                            + ", ".join(map(fmt_level, levels))))
                start[cell] = levels[0]
            elif inputs.median(cell) is not None:
                start[cell] = snap(inputs.median(cell), WALK_QUANTUM)
            else:
                start[cell] = None
    patches, seen = [], set()
    for cell, level in start.items():
        if cell in seen:
            continue
        members, pending = {cell}, [cell]
        seen.add(cell)
        while pending and level is not None:
            current = pending.pop()
            for other in room_neighbours(current):
                if other in start and other not in seen and start[other] == level \
                        and inputs.joined(current, other):
                    seen.add(other)
                    members.add(other)
                    pending.append(other)
        pinned = {start[c] for c in members if c in pins}
        patch = Patch(members, min(pinned) if pinned else None)
        patch.level = patch.pin if patch.pin is not None else \
            best_level(inputs, members, patch_forbidden(members, forbidden))
        patches.append(patch)
    return patches


def joined_patches(inputs: RoomInputs, a: Patch, b: Patch) -> bool:
    return any(inputs.joined(c, other) for c in a.cells for other in room_neighbours(c) if other in b.cells)


def merge_patches(inputs: RoomInputs, patches: list[Patch], forbidden) -> list[Patch]:
    while True:
        best = None
        for i, a in enumerate(patches):
            for b in patches[i + 1:]:
                if not joined_patches(inputs, a, b):
                    continue
                if a.pin is not None and b.pin is not None and a.pin != b.pin:
                    continue
                union = a.cells | b.cells
                pin = a.pin if a.pin is not None else b.pin
                level = pin if pin is not None else best_level(
                    inputs, union, patch_forbidden(union, forbidden))
                if level is None:
                    level = a.level if a.level is not None else b.level
                gain = (patch_cost(inputs, a.cells, a.level) + patch_cost(inputs, b.cells, b.level)
                        + edge_cost(inputs, a, b) - patch_cost(inputs, union, level))
                if gain >= 0 and (best is None or gain > best[0]):
                    best = (gain, a, b, pin, level)
        if best is None:
            return patches
        _, a, b, pin, level = best
        merged = Patch(a.cells | b.cells, pin)
        merged.level = level
        patches = [p for p in patches if p is not a and p is not b] + [merged]


def joined_components(inputs: RoomInputs) -> dict[tuple[int, int], int]:
    component: dict[tuple[int, int], int] = {}
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            if not inputs.is_walkable((x, z)) or (x, z) in component:
                continue
            label, pending = len(component), [(x, z)]
            component[(x, z)] = label
            while pending:
                current = pending.pop()
                for other in room_neighbours(current):
                    if other not in component and inputs.is_walkable(other) and inputs.joined(current, other):
                        component[other] = label
                        pending.append(other)
    return component


def separate_patches(inputs: RoomInputs, draft: Draft, patches: list[Patch], forbidden) -> None:
    """Move a patch off the level of an unjoined walkable neighbour AoM keeps apart."""
    component = joined_components(inputs)
    owner = {cell: patch for patch in patches for cell in patch.cells}
    for _ in range(len(patches) * 4):
        clash = next(((a, b) for a in sorted(owner) for b in room_neighbours(a)
                      if b in owner and owner[a] is not owner[b] and owner[a].level == owner[b].level
                      and not inputs.joined(a, b) and component[a] != component[b]), None)
        if clash is None:
            return
        a, b = clash
        mover = min((owner[a], owner[b]), key=lambda p: (p.pin is not None, len(p.cells)))
        if mover.pin is not None:
            draft.flags.append(Flag(a, "unjoined-same-level", f"AoM keeps ({a[0]},{a[1]}) and "
                                    f"({b[0]},{b[1]}) apart, but both are pinned to {fmt_level(mover.level)}"))
            return
        taken = {owner[n].level for c in mover.cells for n in room_neighbours(c)
                 if n in owner and owner[n] is not mover and not inputs.joined(c, n)}
        level = best_level(inputs, mover.cells, patch_forbidden(mover.cells, forbidden) | taken)
        draft.flags.append(Flag(a, "unjoined-same-level",
                                f"AoM keeps ({a[0]},{a[1]}) and ({b[0]},{b[1]}) apart at one height; "
                                f"{len(mover.cells)} cell(s) moved {fmt_level(mover.level)}->{fmt_level(level)}"))
        mover.level = level


def assign_walkable(inputs: RoomInputs, draft: Draft) -> None:
    pins, forbidden = seam_constraints(inputs, draft)
    patches = merge_patches(inputs, initial_patches(inputs, draft, pins, forbidden), forbidden)
    judged = [inputs.median((x, z)) for z in range(ROOM_H) for x in range(ROOM_W)
              if inputs.median((x, z)) is not None]
    for patch in patches:
        if patch.level is None:
            patch.level = snap(statistics.median(judged), WALK_QUANTUM) if judged else 0.0
            first = min(patch.cells, key=lambda c: (c[1], c[0]))
            draft.flags.append(Flag(first, "no-evidence",
                                    f"{len(patch.cells)} walkable cell(s) with no AoM height and no "
                                    f"authored seam; set to {fmt_level(patch.level)}"))
    separate_patches(inputs, draft, patches, forbidden)
    for patch in patches:
        if patch_forbidden(patch.cells, forbidden) & {patch.level}:
            first = min(patch.cells, key=lambda c: (c[1], c[0]))
            draft.flags.append(Flag(first, "seam-conflict",
                                    f"pinned walkable floor {fmt_level(patch.level)} equals an "
                                    f"authored cell across the seam that AoM does not join"))
        for x, z in patch.cells:
            draft.levels[z][x] = patch.level


def place_climbs(inputs: RoomInputs, draft: Draft) -> None:
    for (a, b), kind in sorted(inputs.joins.items()):
        if not (inputs.is_walkable(a) and inputs.is_walkable(b)) or draft.level(a) == draft.level(b):
            continue
        low, high = (a, b) if draft.level(a) < draft.level(b) else (b, a)
        climb = Climb(low, high, draft.level(low), draft.level(high), kind)
        draft.climbs.append(climb)
        draft.decisions.append(f"climb ({low[0]},{low[1]})->({high[0]},{high[1]}) "
                               f"{fmt_level(climb.bottom)}->{fmt_level(climb.top)} on AoM "
                               f"{'ladder/vine channel' if kind == 'channel' else 'sloped ground'}")
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            cell = (x, z)
            if not inputs.is_walkable(cell):
                continue
            for other in seam_neighbours(cell):
                seam = inputs.seams.get(other)
                if seam is None or not seam.authored or not seam.joined or seam.level is None \
                        or seam.level == draft.level(cell):
                    continue
                a, b = draft.level(cell), seam.level
                low, high = (cell, other) if a < b else (other, cell)
                draft.climbs.append(Climb(low, high, min(a, b), max(a, b), "seam"))
                draft.flags.append(Flag(cell, "seam-climb",
                                        f"climb across the seam to ({other[0]},{other[1]}) "
                                        f"{fmt_level(min(a, b))}->{fmt_level(max(a, b))}"))


def blocked_target(inputs: RoomInputs, draft: Draft, cell: tuple[int, int]) -> float:
    if inputs.median(cell) is not None:
        return inputs.median(cell)
    around = [inputs.median(other) for other in room_neighbours(cell) if inputs.median(other) is not None]
    if around:
        return statistics.median(around)
    walk = [draft.level(other) for other in room_neighbours(cell) if inputs.is_walkable(other)]
    return max(walk) + 1.0 if walk else 0.0


def assign_blocked(inputs: RoomInputs, draft: Draft) -> None:
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            cell = (x, z)
            if inputs.is_walkable(cell):
                continue
            forbidden = set(inputs.reaches.get(cell, set()))
            for other in room_neighbours(cell):
                if inputs.is_walkable(other):
                    forbidden.add(draft.level(other))
            for other in seam_neighbours(cell):
                seam = inputs.seams.get(other)
                if seam is not None and seam.authored and (seam.walkable or seam.reached) \
                        and seam.level is not None:
                    forbidden.add(seam.level)
            target = blocked_target(inputs, draft, cell)
            start = snap(target, BLOCK_QUANTUM)
            order = (-1, 1) if inputs.water[z][x] else (1, -1)
            candidates = [start] + [start + sign * step * BLOCK_QUANTUM
                                    for step in range(1, 64) for sign in order]
            level = next(value for value in candidates if value not in forbidden)
            draft.levels[z][x] = level
            if level != start:
                draft.decisions.append(f"blocked ({x},{z}) {fmt_level(start)}->{fmt_level(level)} "
                                       f"off its walkable neighbours")


def note_ambiguity(inputs: RoomInputs, draft: Draft) -> None:
    for cell, notes in sorted(inputs.ambiguity.items(), key=lambda item: (item[0][1], item[0][0])):
        for note in notes:
            draft.flags.append(Flag(cell, "aom-ambiguous", note))
    for cell, levels in sorted(inputs.reaches.items(), key=lambda item: (item[0][1], item[0][0])):
        if inputs.is_walkable(cell) and draft.level(cell) in levels:
            draft.flags.append(Flag(cell, "neighbour-climb",
                                    f"an authored neighbour's climb ({'/'.join(map(fmt_level, sorted(levels)))}) "
                                    f"lands here at {fmt_level(draft.level(cell))}"))


def record_seams(inputs: RoomInputs, draft: Draft) -> None:
    for (x, z), seam in sorted(inputs.seams.items(), key=lambda item: (item[0][1], item[0][0])):
        if seam.authored:
            continue
        inner = (min(max(x, 0), ROOM_W - 1), min(max(z, 0), ROOM_H - 1))
        level = fmt_level(draft.level(inner))
        if seam.joined:
            draft.seam_notes.append(f"({x},{z}) must meet level {level} from ({inner[0]},{inner[1]})")
        elif inputs.is_walkable(inner):
            draft.seam_notes.append(f"({x},{z}) is not joined to ({inner[0]},{inner[1]}): keep it off "
                                    f"level {level}")
        elif seam.walkable:
            draft.seam_notes.append(f"({x},{z}) is AoM-walkable: keep it off blocked level {level}")


def solve(inputs: RoomInputs) -> Draft:
    draft = Draft([[not walkable for walkable in row] for row in inputs.walkable])
    assign_walkable(inputs, draft)
    place_climbs(inputs, draft)
    assign_blocked(inputs, draft)
    note_ambiguity(inputs, draft)
    record_seams(inputs, draft)
    return draft


def document(map_index: int, room: tuple[int, int], draft: Draft) -> str:
    lines = [f"# Map ${map_index:02x} room ({room[0]},{room[1]}): AoM's walkable ground and heights, drafted by "
             f"tools/room_draft.py.",
             "# Walkable cells share whole levels where AoM joins them; `x` marks a blocked cell, "
             "whose level",
             "# none of its walkable neighbours has.",
             *draft.level_rows()]
    kinds = {climb.kind for climb in draft.climbs}
    notes = {"ground": "ramps follow AoM's sloped ground", "channel": "ladder and vine climbs "
             "follow AoM's climb channels", "seam": "seam climbs meet a neighbour on another level"}
    if draft.climbs:
        lines.append("")
        lines.append("# One centre-to-centre climb per joined edge between two levels; "
                     + "; ".join(notes[kind] for kind in sorted(kinds)) + ".")
        lines.extend(climb.record() for climb in draft.climbs)
    return "\n".join(lines) + "\n"
