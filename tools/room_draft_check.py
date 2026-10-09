"""Check a drafted (or authored) room of one map against AoM's walkability through the shipping
Lua owners.

`probe` runs tools/room_draft_probe.lua under luajit over the committed terrain with drafts
overlaid: floors through love/world/terrain.lua, climb corridors through Terrain.climb_contains,
and a half-cell reach search through love/game/navigation_reach.lua bounded to the room and its
authored neighbours, with the authored props. `evaluate` turns that into violations:

- a link into a blocked cell of the room, or from it into a neighbour's blocked cell;
- joined walkable cells the room's own movement does not connect, or walkable cells it connects
  that the walkability authority keeps apart;
- a seam opening (joined across the seam, neighbour authored) the movement cannot cross;
- a climb corridor touching any cell off its guest path whose floor is the climb's bottom or top
  level, or a guest path crossing a blocked cell at either level;
- a floor that differs from the drafted level (a map-space support overriding the room);
- a floor whose ground (the `x` marker) disagrees with the cell's walkability.

`walkable(cell)` and `joined(a, b)` are the walkability authority's answers for map-space cells
(AoM's, from tools/aom_cell_classes.py, in the drafting tool).

`app_gate` runs love/app/authored_reach_selftest.lua, the App-level final gate, over the overlay.
"""

from __future__ import annotations

import pathlib
import shutil
import subprocess

ROOT = pathlib.Path(__file__).resolve().parents[1]
PROBE = ROOT / "tools/room_draft_probe.lua"
TERRAIN_DIR = "data/diorama/terrain"
ROOM_W, ROOM_H = 10, 8
SIDES = {"north": (0, -1), "south": (0, 1), "west": (-1, 0), "east": (1, 0)}


class CheckError(RuntimeError):
    """The probe could not answer: luajit missing, or the shipping parser refused the terrain."""


def room_name(map_index: int, room: tuple[int, int]) -> str:
    return f"{map_index:02x}-{room[0]:02x}-{room[1]:02x}.terrain"


def name_room(map_index: int, name: str) -> tuple[int, int] | None:
    """The room a `<map>-<x>-<y>.terrain` file name holds, or None for another map's file."""
    stem = pathlib.PurePosixPath(name).name
    parts = stem.removesuffix(".terrain").split("-")
    if len(parts) != 3 or not stem.endswith(".terrain") or int(parts[0], 16) != map_index:
        return None
    return int(parts[1], 16), int(parts[2], 16)


def room_of(cell: tuple[int, int]) -> tuple[int, int]:
    return cell[0] // ROOM_W, cell[1] // ROOM_H


class Overlay:
    """One map's committed terrain with some room files hidden and drafts (room -> text) laid over."""

    def __init__(self, map_index: int, root: str | None = TERRAIN_DIR, hidden=(), drafts=None,
                 virtual=None) -> None:
        self.map = map_index
        self.root = root
        self.hidden = set(hidden)
        self.drafts: dict[tuple[int, int], str] = dict(drafts or {})
        self.virtual: dict[str, str] = dict(virtual or {})

    def with_draft(self, room: tuple[int, int], text: str) -> "Overlay":
        return Overlay(self.map, self.root, self.hidden, {**self.drafts, room: text}, self.virtual)

    def committed_rooms(self) -> set[tuple[int, int]]:
        if self.root is None:
            return set()
        return {room for path in (ROOT / self.root).glob(f"{self.map:02x}-??-??.terrain")
                if (room := name_room(self.map, path.name)) is not None}

    def authored(self) -> set[tuple[int, int]]:
        hidden = {room for name in self.hidden if (room := name_room(self.map, name)) is not None}
        virtual = {room for path in self.virtual if (room := name_room(self.map, path)) is not None}
        return (self.committed_rooms() - hidden) | set(self.drafts) | virtual

    def directives(self) -> list[str]:
        directory = self.root or "virtual"
        lines = [f"map {self.map:02x}"] + ([f"root {self.root}"] if self.root else [])
        lines += [f"hide {name}" for name in sorted(self.hidden)]
        files = {f"{directory}/{room_name(self.map, room)}": text for room, text in self.drafts.items()}
        files.update(self.virtual)
        for path, text in sorted(files.items()):
            body = text.splitlines()
            lines.append(f"file {path} {len(body)}")
            lines.extend(body)
        return lines


class ProbeResult:
    def __init__(self) -> None:
        self.floors: dict[tuple[float, float], float | None] = {}
        self.grounds: dict[tuple[float, float], float | None] = {}
        # The cell the feet stand on at each floor point (Terrain:standing_cell); None with no floor.
        self.cells: dict[tuple[float, float], tuple[int, int] | None] = {}
        self.climbs: dict[int, tuple[float, ...]] = {}
        self.paths: dict[int, list[tuple[int, int, float | None]]] = {}
        self.touches: list[tuple[int, int, int, float]] = []
        self.links: set[tuple[tuple[int, int], tuple[int, int]]] = set()
        self.reaches: dict[tuple[int, int], set[float]] = {}
        self.nofloor: list[tuple[float, float]] = []


def level_value(text: str) -> float | None:
    return None if text == "nil" else float(text)


def run_luajit(lines: list[str]) -> str:
    luajit = shutil.which("luajit")
    if luajit is None:
        raise CheckError("luajit is not installed (Fedora: sudo dnf install luajit; Debian/Ubuntu: "
                         "sudo apt install luajit; macOS: brew install luajit)")
    result = subprocess.run([luajit, str(PROBE)], cwd=ROOT, check=False, text=True,
                            capture_output=True, input="\n".join(lines) + "\n")
    if result.returncode != 0:
        raise CheckError(f"the shipping Lua owners refused the overlay: {result.stderr.strip()}")
    return result.stdout


def probe(overlay: Overlay, rooms, target: tuple[int, int] | None, floors, starts,
          props: bool = True, reach: tuple[int, int] | None = None) -> ProbeResult:
    """`reach` asks which cells of that room any loaded climb corridor reaches, and at what levels."""
    lines = overlay.directives()
    if props:
        lines.append("props")
    lines += [f"room {x} {z}" for x, z in sorted(rooms)]
    if target is not None:
        lines.append(f"target {target[0]} {target[1]}")
    if reach is not None:
        lines.append(f"reach {reach[0]} {reach[1]}")
    lines += [f"floor {x!r} {z!r}" for x, z in floors]
    lines += [f"start {x!r} {z!r}" for x, z in starts]
    result = ProbeResult()
    for line in run_luajit(lines).splitlines():
        kind, *fields = line.split()
        if kind == "floor":
            point = (float(fields[0]), float(fields[1]))
            result.floors[point] = level_value(fields[2])
            result.grounds[point] = level_value(fields[3])
            result.cells[point] = None if fields[4] == "-" else (int(fields[4]), int(fields[5]))
        elif kind == "climb":
            result.climbs[int(fields[0])] = tuple(float(value) for value in fields[1:])
        elif kind == "path":
            result.paths.setdefault(int(fields[0]), []).append(
                (int(fields[1]), int(fields[2]), level_value(fields[3])))
        elif kind == "touch":
            result.touches.append((int(fields[0]), int(fields[1]), int(fields[2]), float(fields[3])))
        elif kind == "link":
            values = [int(value) for value in fields]
            result.links.add(((values[0], values[1]), (values[2], values[3])))
        elif kind == "reach":
            result.reaches.setdefault((int(fields[0]), int(fields[1])), set()).update(
                (float(fields[2]), float(fields[3])))
        elif kind == "nofloor":
            result.nofloor.append((float(fields[0]), float(fields[1])))
    return result


def spawn_reach(overlay: Overlay, grid: tuple[int, int]) -> set[tuple[int, int]] | None:
    """Rooms the shipping movement reaches from the New Game spawn, props included; None when the
    spawn is on another map."""
    lines = overlay.directives() + ["props", "spawn"]
    lines += [f"room {x} {z}" for z in range(grid[1]) for x in range(grid[0])]
    reached = set()
    for line in run_luajit(lines).splitlines():
        kind, *fields = line.split()
        if kind == "spawn-map":
            return None
        if kind == "link":
            values = [int(value) for value in fields]
            reached.add(room_of((values[0], values[1])))
            reached.add(room_of((values[2], values[3])))
    return reached


def app_gate(overlay: Overlay, rom: pathlib.Path) -> tuple[bool, str]:
    output = run_luajit(overlay.directives() + [f"app {rom}"])
    verdict = [line for line in output.splitlines() if line.startswith("app ")]
    summary = [line for line in output.splitlines() if line.startswith("authored reach:")]
    ok = bool(verdict) and verdict[-1] == "app ok"
    return ok, (summary[-1] if ok and summary else (verdict[-1] if verdict else output.strip()))


# ---- evaluation ----------------------------------------------------------------------------------

class UnionFind:
    def __init__(self) -> None:
        self.parent: dict = {}

    def find(self, item):
        self.parent.setdefault(item, item)
        while self.parent[item] != item:
            self.parent[item] = self.parent[self.parent[item]]
            item = self.parent[item]
        return item

    def union(self, a, b) -> None:
        self.parent[self.find(a)] = self.find(b)


class Opening:
    """A run of edge cells the authority joins to the neighbour room."""

    __slots__ = ("side", "cells", "status", "group", "authority_group")

    def __init__(self, side: str, cells: list[tuple[int, int]]) -> None:
        self.side, self.cells = side, cells
        self.status, self.group, self.authority_group = "pending", None, None

    def label(self) -> str:
        axis = [c[0] for c in self.cells] if self.side in ("north", "south") else [c[1] for c in self.cells]
        return f"{self.side}[{min(axis) % (ROOM_W if self.side in ('north', 'south') else ROOM_H)}" \
               f"..{max(axis) % (ROOM_W if self.side in ('north', 'south') else ROOM_H)}]"


class CheckResult:
    def __init__(self) -> None:
        self.violations: list[str] = []
        self.notes: list[str] = []
        self.openings: list[Opening] = []

    @property
    def passed(self) -> bool:
        return not self.violations


def lattice_points(room: tuple[int, int]) -> list[tuple[float, float]]:
    """Every 1/16 position of the room, the positions movement can stand on."""
    return [(room[0] * ROOM_W + i / 16, room[1] * ROOM_H + j / 16)
            for j in range(ROOM_H * 16) for i in range(ROOM_W * 16)]


def room_cells(room: tuple[int, int]):
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            yield room[0] * ROOM_W + x, room[1] * ROOM_H + z


def local_starts(rooms, authored, walkable) -> list[tuple[float, float]]:
    """A reach search starts at the centre of every walkable cell of each authored local room."""
    return [(x + 0.5, z + 0.5) for room in sorted(rooms) if room in authored
            for x, z in room_cells(room) if walkable((x, z))]


def find_openings(target: tuple[int, int], walkable, joined) -> list[Opening]:
    openings = []
    x0, z0 = target[0] * ROOM_W, target[1] * ROOM_H
    edges = {"north": [(x0 + x, z0) for x in range(ROOM_W)],
             "south": [(x0 + x, z0 + ROOM_H - 1) for x in range(ROOM_W)],
             "west": [(x0, z0 + z) for z in range(ROOM_H)],
             "east": [(x0 + ROOM_W - 1, z0 + z) for z in range(ROOM_H)]}
    for side, cells in edges.items():
        dx, dz = SIDES[side]
        run: list[tuple[int, int]] = []
        for cell in cells + [None]:
            other = None if cell is None else (cell[0] + dx, cell[1] + dz)
            crossing = cell is not None and walkable(cell) and walkable(other) and bool(joined(cell, other))
            if crossing:
                run.append(cell)
            elif run:
                openings.append(Opening(side, run))
                run = []
    return openings


def evaluate(target: tuple[int, int], walkable, joined, authored, result: ProbeResult,
             expected=None) -> CheckResult:
    """`expected` is the drafted 8x10 levels."""
    check = CheckResult()
    inside = set(room_cells(target))
    for start in result.nofloor:
        cell = (int(start[0]), int(start[1]))
        if cell in inside:
            check.violations.append(f"walkable cell {local(cell)} has no floor")
    for a, b in sorted(result.links):
        if b in inside and not walkable(b):
            check.violations.append(f"blocked cell {local(b)} is entered from "
                                    f"{local(a) if a in inside else map_cell(a)}")
        elif a in inside and b not in inside and not walkable(b):
            check.violations.append(f"{local(a)} walks into the neighbour's blocked cell {map_cell(b)}")
    native, authority = UnionFind(), UnionFind()
    for a, b in result.links:
        if a in inside and b in inside:
            native.union(a, b)
    walk_cells = [cell for cell in sorted(inside) if walkable(cell)]
    for cell in walk_cells:
        native.find(cell)
        authority.find(cell)
        for other in ((cell[0] + 1, cell[1]), (cell[0], cell[1] + 1)):
            if other in inside and walkable(other) and joined(cell, other):
                authority.union(cell, other)
    for cell in walk_cells:
        for other in ((cell[0] + 1, cell[1]), (cell[0], cell[1] + 1)):
            if other in inside and walkable(other) and joined(cell, other) \
                    and native.find(cell) != native.find(other):
                check.violations.append(f"{local(cell)}-{local(other)} are joined but the draft "
                                        f"does not connect them")
    regions_of: dict = {}
    for cell in walk_cells:
        regions_of.setdefault(native.find(cell), set()).add(authority.find(cell))
    for regions in regions_of.values():
        if len(regions) > 1:
            check.violations.append(f"the draft joins {len(regions)} walkable regions kept apart")
    for index, (sx, sz, ex, ez, bottom, top, _) in sorted(result.climbs.items()):
        for cell_x, cell_z, level in result.paths.get(index, []):
            cell = (cell_x, cell_z)
            if level in (bottom, top) and not walkable(cell):
                check.violations.append(f"climb {index} runs through blocked {local(cell)} at "
                                        f"level {level:g}")
    for index, cell_x, cell_z, level in result.touches:
        check.violations.append(f"climb {index} corridor touches {local((cell_x, cell_z))} at its "
                                f"{'bottom' if level == result.climbs[index][4] else 'top'} "
                                f"level {level:g}")
    if expected is not None:
        overridden: dict[tuple[int, int], set] = {}
        for point, floor in result.floors.items():
            cell = result.cells[point]
            if cell in inside and floor != expected[cell[1] - target[1] * ROOM_H][cell[0] - target[0] * ROOM_W]:
                overridden.setdefault(cell, set()).add(floor)
        for cell, floors in sorted(overridden.items()):
            check.violations.append(f"{local(cell)} floor is {'/'.join(map(str, sorted(floors, key=str)))} "
                                    f"in part, not the drafted level: a map-space support overrides it")
    marked = set()
    for point, floor in result.floors.items():
        cell = result.cells[point]
        if cell is not None and floor is not None and (result.grounds[point] is None) == walkable(cell):
            marked.add(cell)
    for cell in sorted(marked & inside):
        check.violations.append(f"{local(cell)} is {'walkable' if walkable(cell) else 'blocked'} but its "
                                f"floor is {'marked blocked' if walkable(cell) else 'ground'}")
    everything = UnionFind()
    for a, b in result.links:
        everything.union(a, b)
    check.openings = find_openings(target, walkable, joined)
    for opening in check.openings:
        dx, dz = SIDES[opening.side]
        neighbour = room_of((opening.cells[0][0] + dx, opening.cells[0][1] + dz))
        if neighbour in authored:
            closed = [cell for cell in opening.cells
                      if (cell, (cell[0] + dx, cell[1] + dz)) not in result.links
                      and ((cell[0] + dx, cell[1] + dz), cell) not in result.links]
            opening.status = "closed" if closed else "open"
            for cell in closed:
                check.violations.append(f"seam opening {local(cell)} -> {map_cell((cell[0] + dx, cell[1] + dz))} "
                                        f"is joined but not crossable")
        opening.group = everything.find(opening.cells[0])
        opening.authority_group = authority.find(opening.cells[0])
    return check


def local(cell: tuple[int, int]) -> str:
    return f"({cell[0] % ROOM_W},{cell[1] % ROOM_H})"


def map_cell(cell: tuple[int, int]) -> str:
    return f"room ({cell[0] // ROOM_W},{cell[1] // ROOM_H}) cell {local(cell)}"


def opening_groups(openings: list[Opening], attribute: str) -> list[list[str]]:
    groups: dict = {}
    for opening in openings:
        groups.setdefault(getattr(opening, attribute), []).append(opening.label())
    return sorted(sorted(group) for group in groups.values())
