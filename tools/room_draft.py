#!/usr/bin/env python3
"""Draft, check and promote hand-authored terrain rooms of any AoM-registered map.

    uv run --frozen python tools/room_draft.py draft 4,7            # one room
    uv run --frozen python tools/room_draft.py --map 0e batch 0,0 1,0 0,1 1,1
    uv run --frozen python tools/room_draft.py batch 4,7 4,8 2,7    # dependency order
    uv run --frozen python tools/room_draft.py batch --rect 5,2:8,4 --app-gate
    uv run --frozen python tools/room_draft.py check 3,7            # a committed room
    uv run --frozen python tools/room_draft.py promote 4,7 4,8      # reviewed drafts -> data/
    uv run --frozen python tools/room_draft.py mask 3,7 3,8 7,3     # App reach test's AoM masks
    uv run --frozen python tools/room_draft.py --map 0e surfaces --all  # rewrite committed surface rows
    uv run --frozen python tools/room_draft.py --selftest           # cache-free

`--map` (hex, default 00) picks the FFA map and its AoM registration (tools/aom_world_cache.py).
`draft` writes scratch/room-draft/MM-XX-YY.terrain and .review.txt. The terrain is complete: AoM
walkability, joins and climb channels (tools/aom_cell_classes.py), seams with authored neighbours, climbs and blocked levels are solved by
tools/room_draft_solver.py, and tools/room_draft_check.py checks the result through the shipping
Lua parser, corridor rule and movement over the room and its authored neighbours. The review file
lists only what the draft could not decide with confidence, the check, AoM agreement, how AoM's
walkability compares with FFA land (actors still collide against FFA tiles) and, for a
room that is already committed, the cell-by-cell difference. A committed room is re-drafted as if
it were absent. `batch` drafts rooms outward from authored ones, each draft constraining the next;
`--app-gate` then runs love/app/authored_reach_selftest.lua over every draft. `promote` re-checks a
set of drafts together against the current tree and the App gate, then copies them into
data/diorama/terrain/. `mask`
regenerates PILOT_MASKS, the per-cell AoM walkability love/app/authored_reach_selftest.lua holds the
masked rooms to (map $00 only). Every draft ends with AoM's surface classes (tools/aom_surfaces.py);
`surfaces` rewrites only that block of committed rooms, leaving their levels and climbs alone.

AoM heights and surfaces need the map's private caches (data/generated/aom/M####.aomworld and
.aomsurfaces, built by tools/aom_world_import.py); this is a maintainer tool.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools" / "extract"))

import aom_room_reference as reference                                  # noqa: E402
import aom_cell_classes as classes                                      # noqa: E402
import aom_surfaces as surfaces                                         # noqa: E402
import aom_world_cache as cache                                         # noqa: E402
import room_draft_check as checker                                      # noqa: E402
import room_draft_solver as solver                                      # noqa: E402
from contact_sheet import point_arg                                     # noqa: E402
from ffa_room_cells import FfaMapCells                                  # noqa: E402
from ffa_rom import Rom, RomError, map_arg                              # noqa: E402

OUT_DIR = ROOT / "scratch/room-draft"
PILOT_MASKS = ROOT / "love/app/authored_reach_pilot_walkable.lua"
CHECK_LISTED = 12
ROOM_W, ROOM_H = solver.ROOM_W, solver.ROOM_H


class DraftError(ValueError):
    """A reason no draft, check or promotion was produced."""


class Context:
    """AoM's walkability (the world authority) and the FFA ROM's land bits (reported beside it),
    each decoded once per run."""

    def __init__(self, args) -> None:
        self.rom_path = reference.plateaus.resolve_ffa_rom(args.rom)
        if self.rom_path is None or not self.rom_path.is_file():
            raise DraftError("no FFA ROM (checked --rom, $FFA_ROM, third_party/FFA-Disassembly/rom.gb)")
        self.map = args.map
        self.registration = cache.registration(args.map)
        self.grid = self.registration.grid
        self.ffa = FfaMapCells(Rom(self.rom_path.read_bytes()), args.map)
        self.cache_path = args.cache
        self.cache_rooms = None
        self.columns: dict[int, dict] = {}
        self.sampled: set[int] = set()
        self.tops: dict = {}
        self.walls: list = []
        self.rails: list = []
        self.world: classes.AomWorld | None = None

    def rooms(self):
        if self.cache_rooms is None:
            self.cache_rooms = reference.load_cache(self.registration, self.cache_path)[1]
        return self.cache_rooms

    def overlay(self, **fields) -> checker.Overlay:
        return checker.Overlay(self.map, **fields)

    def name(self, room: tuple[int, int]) -> str:
        return checker.room_name(self.map, room)

    def cover(self, room: tuple[int, int]) -> classes.AomWorld:
        """AoM's classes over the room's column and both neighbouring columns."""
        wanted = {column for column in (room[0] - 1, room[0], room[0] + 1)
                  if 0 <= column < self.grid[0]} - self.sampled
        if wanted or self.world is None:
            selected = [r for r in self.rooms() if r.x in wanted]
            self.tops.update(cache.top_floors(selected, self.grid, classes_per_cell()))
            self.walls += [t for _, t in cache.steep_triangles(selected, classes.WALL_MASK)]
            self.rails += [t for _, t in cache.steep_triangles(selected, classes.CLIMB_RAIL_MASK)]
            self.sampled |= wanted
            self.world = classes.AomWorld(self.tops, self.walls, self.rails, classes_per_cell())
        return self.world

    def walkable(self, cell: tuple[int, int]) -> bool:
        return self.world.cell(cell).walkable

    def joined(self, a: tuple[int, int], b: tuple[int, int]) -> str | None:
        return self.world.join(a, b)[0]

    def ffa_walkable(self, cell: tuple[int, int]) -> bool:
        return self.ffa.open_land(*cell)

    def aom(self, room: tuple[int, int]):
        if room[0] not in self.columns:
            heights, _ = reference.sample_columns(self.rooms(), self.grid, {room[0]}, with_visual=False)
            self.columns[room[0]] = heights["world"]
        return reference.room_reference(self.columns[room[0]], {}, *room)


def classes_per_cell() -> int:
    return reference.PER_CELL


class Outcome:
    def __init__(self, map_index: int, room: tuple[int, int]) -> None:
        self.room = room
        self.map = map_index
        self.draft: solver.Draft | None = None
        self.text = ""
        self.check: checker.CheckResult | None = None
        self.judged = self.over = 0
        self.seconds = 0.0
        self.diff: list[str] = []
        self.ffa: dict[str, int] = {}

    @property
    def flagged_cells(self) -> int:
        return len({flag.cell for flag in self.draft.flags})


def ring(room: tuple[int, int]):
    """(room-local, map-space) for every cell just outside the room's four edges."""
    x0, z0 = room[0] * ROOM_W, room[1] * ROOM_H
    for x in range(ROOM_W):
        yield (x, -1), (x0 + x, z0 - 1)
        yield (x, ROOM_H), (x0 + x, z0 + ROOM_H)
    for z in range(ROOM_H):
        yield (-1, z), (x0 - 1, z0 + z)
        yield (ROOM_W, z), (x0 + ROOM_W, z0 + z)


def neighbour_rooms(room: tuple[int, int], grid: tuple[int, int]) -> list[tuple[int, int]]:
    return [(room[0] + dx, room[1] + dz) for dx, dz in solver.NEIGHBOURS
            if 0 <= room[0] + dx < grid[0] and 0 <= room[1] + dz < grid[1]]


def centres(room: tuple[int, int]) -> list[tuple[float, float]]:
    return [(x + 0.5, z + 0.5) for x, z in checker.room_cells(room)]


def room_inputs(context: Context, room: tuple[int, int], overlay: checker.Overlay) -> solver.RoomInputs:
    world = context.cover(room)
    authored = overlay.authored()
    cells = list(ring(room))
    neighbours = [other for other in neighbour_rooms(room, context.grid) if other in authored]
    starts = checker.local_starts(neighbours, authored, context.walkable)
    probed = checker.probe(overlay, neighbours, None, [(x + 0.5, z + 0.5) for _, (x, z) in cells],
                           starts, reach=room)
    reached = {(int(x), int(z)) for x, z in starts} - {(int(x), int(z)) for x, z in probed.nofloor}
    reached |= {cell for link in probed.links for cell in link}
    x0, z0 = room[0] * ROOM_W, room[1] * ROOM_H

    def map_cell(local):
        return x0 + local[0], z0 + local[1]

    def inner_of(local):
        return min(max(local[0], 0), ROOM_W - 1), min(max(local[1], 0), ROOM_H - 1)

    seams = {}
    for local, (x, z) in cells:
        outside = not (0 <= x < context.grid[0] * ROOM_W and 0 <= z < context.grid[1] * ROOM_H)
        inner = map_cell(inner_of(local))
        walkable = not outside and context.walkable((x, z))
        seams[local] = solver.SeamCell(
            walkable=walkable,
            joined=walkable and context.walkable(inner) and context.joined(inner, (x, z)) is not None,
            level=probed.floors.get((x + 0.5, z + 0.5)),
            authored=not outside and checker.room_of((x, z)) in authored,
            reached=(x, z) in reached)
    grid = [[world.cell(map_cell((x, z))) for x in range(ROOM_W)] for z in range(ROOM_H)]
    joins, ambiguity = {}, {}
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            if grid[z][x].ambiguity:
                ambiguity[(x, z)] = list(grid[z][x].ambiguity)
            for other in ((x + 1, z), (x, z + 1)):
                if not solver.inside(other) or not (grid[z][x].walkable and grid[other[1]][other[0]].walkable):
                    continue
                kind, passable = world.join(map_cell((x, z)), map_cell(other))
                if kind is not None:
                    joins[((x, z), other)] = kind
                elif passable:
                    ambiguity.setdefault((x, z), []).append(
                        f"narrow passage to ({other[0]},{other[1]}): {passable} of "
                        f"{classes_per_cell()} edge samples")
    for channel in world.channels:
        local = (channel.cell[0] - x0, channel.cell[1] - z0)
        if solver.inside(local) and world.channel_top(channel) is None:
            ambiguity.setdefault(local, []).append(
                f"AoM climb channel {channel.low:g}..{channel.high:g} has no walkable top")
    return solver.RoomInputs(
        walkable=[[cell.walkable for cell in row] for row in grid],
        water=[[cell.water for cell in row] for row in grid],
        aom=[[cell.level for cell in row] for row in grid],
        joins=joins, seams=seams,
        reaches={(x - x0, z - z0): levels for (x, z), levels in probed.reaches.items()},
        ambiguity=ambiguity)


def ffa_comparison(context: Context, room: tuple[int, int]) -> dict[str, int]:
    """How AoM's walkability compares with FFA open land, which actors still collide against."""
    counts = {"both walkable": 0, "both blocked": 0, "AoM only": 0, "FFA only": 0}
    for cell in checker.room_cells(room):
        aom, ffa = context.walkable(cell), context.ffa_walkable(cell)
        counts["both walkable" if aom and ffa else "both blocked" if not (aom or ffa)
               else "AoM only" if aom else "FFA only"] += 1
    return counts


def check_room(context: Context, room: tuple[int, int], overlay: checker.Overlay, expected=None) \
        -> tuple[checker.CheckResult, checker.ProbeResult]:
    authored = overlay.authored()
    local = [room] + [other for other in neighbour_rooms(room, context.grid) if other in authored]
    context.cover(room)
    result = checker.probe(overlay, local, room, checker.lattice_points(room),
                           checker.local_starts(local, authored, context.walkable))
    return checker.evaluate(room, context.walkable, context.joined, authored, result, expected), result


def agreement(context: Context, room: tuple[int, int], result: checker.ProbeResult) -> tuple[int, int]:
    compared = reference.compare_room(room, context.aom(room), result.floors)
    return compared.judged, compared.over


def committed_diff(context: Context, room: tuple[int, int], draft: solver.Draft) -> list[str]:
    """Cell-by-cell difference from the committed file, read through the shipping parser."""
    committed = checker.probe(context.overlay(), [], room, centres(room), [], props=False)
    lines, changed = [], 0
    for z in range(ROOM_H):
        row = []
        for x in range(ROOM_W):
            old = committed.floors[(room[0] * ROOM_W + x + 0.5, room[1] * ROOM_H + z + 0.5)]
            new = draft.levels[z][x]
            same = old == new
            changed += not same
            row.append(f"{'.' if old is None else f'{old:g}':>4}{'=' if same else '>'}"
                       f"{'.' if new is None else f'{new:g}':<4}")
        lines.append(f"  z{z} " + " ".join(row))
    old_climbs = [f"  - climb {' '.join(f'{v:g}' for v in values)}"
                  for _, values in sorted(committed.climbs.items())]
    return [f"committed vs draft (old=new / old>new): {changed} of 80 cells differ", *lines,
            f"committed climbs ({len(old_climbs)}, map-space guest path, bottom top half-width):",
            *old_climbs]


def draft_room(context: Context, room: tuple[int, int], overlay: checker.Overlay,
               out_dir: pathlib.Path) -> tuple[Outcome, checker.Overlay]:
    started = time.perf_counter()
    outcome = Outcome(context.map, room)
    hidden = overlay.hidden | ({context.name(room)} if room in overlay.committed_rooms() else set())
    base = checker.Overlay(overlay.map, overlay.root, hidden,
                           {key: text for key, text in overlay.drafts.items() if key != room},
                           overlay.virtual)
    outcome.draft = solver.solve(room_inputs(context, room, base))
    stem = out_dir / context.name(room).removesuffix(".terrain")
    outcome.text = surfaces.with_rows(solver.document(context.map, room, outcome.draft),
                                      surfaces.room_rows(context.registration, room))
    with_draft = base.with_draft(room, outcome.text)
    outcome.check, result = check_room(context, room, with_draft, outcome.draft.levels)
    outcome.judged, outcome.over = agreement(context, room, result)
    outcome.ffa = ffa_comparison(context, room)
    outcome.seconds = time.perf_counter() - started
    if room in context.overlay().committed_rooms():
        outcome.diff = committed_diff(context, room, outcome.draft)
    out_dir.mkdir(parents=True, exist_ok=True)
    pathlib.Path(f"{stem}.terrain").write_text(outcome.text, encoding="utf-8")
    pathlib.Path(f"{stem}.review.txt").write_text(review(outcome), encoding="utf-8")
    return outcome, with_draft


def review(outcome: Outcome) -> str:
    draft, check = outcome.draft, outcome.check
    lines = [f"# Review for the map ${outcome.map:02x} room ({outcome.room[0]},{outcome.room[1]}) draft",
             f"check: {'PASS' if check.passed else f'FAIL ({len(check.violations)} violations)'}",
             *[f"  violation: {text}" for text in check.violations],
             f"needs review: {len(draft.flags)} decision(s) on {outcome.flagged_cells} cell(s)",
             *[f"  {flag.line()}" for flag in draft.flags],
             f"AoM world frame: {outcome.judged} judged cells, {outcome.over} more than "
             f"{reference.TOLERANCE:g} cell from the median",
             "AoM walkability vs FFA land (information; actors collide against FFA): "
             + ", ".join(f"{key} {value}" for key, value in outcome.ffa.items()),
             "seam openings (AoM joins across the seam):",
             *[f"  {opening.label()} {opening.status}" for opening in check.openings],
             f"  connected by movement: {checker.opening_groups(check.openings, 'group')}",
             f"  joined inside the room by AoM: {checker.opening_groups(check.openings, 'authority_group')}",
             f"auto-resolved ({len(draft.decisions)}):",
             *[f"  {text}" for text in draft.decisions],
             f"constraints left for unauthored neighbours ({len(draft.seam_notes)}):",
             *[f"  {text}" for text in draft.seam_notes],
             *outcome.diff,
             f"draft + check: {outcome.seconds:.2f} s"]
    return "\n".join(lines) + "\n"


def summary_line(outcome: Outcome) -> str:
    check = outcome.check
    return (f"({outcome.room[0]},{outcome.room[1]})\t{'pass' if check.passed else 'FAIL'}\t"
            f"{len(check.violations)}\t{outcome.flagged_cells}\t{len(outcome.draft.flags)}\t"
            f"{len(outcome.draft.climbs)}\t{outcome.judged}\t{outcome.over}\t"
            f"{sum(o.status == 'open' for o in check.openings)}/"
            f"{sum(o.status == 'pending' for o in check.openings)}/"
            f"{sum(o.status == 'closed' for o in check.openings)}\t"
            + "/".join(str(value) for value in outcome.ffa.values()) + f"\t{outcome.seconds:.2f}")


SUMMARY_HEADER = ("room\tcheck\tviolations\tflagged_cells\tflags\tclimbs\taom_judged\taom_over\t"
                  "openings_open/pending/closed\tffa_bothwalk/bothblock/aomonly/ffaonly\tseconds")


def dependency_order(rooms: list[tuple[int, int]], authored: set[tuple[int, int]],
                     grid: tuple[int, int]) -> list[tuple[int, int]]:
    """Most-constrained first: the room with the most authored or already-drafted neighbours."""
    pending, done, order = set(rooms), set(authored) - set(rooms), []
    while pending:
        room = max(pending, key=lambda r: (sum(n in done for n in neighbour_rooms(r, grid)), -r[1], -r[0]))
        order.append(room)
        pending.discard(room)
        done.add(room)
    return order


def rect_rooms(text: str) -> list[tuple[int, int]]:
    low, high = (point_arg(part) for part in text.split(":"))
    return [(x, y) for y in range(low[1], high[1] + 1) for x in range(low[0], high[0] + 1)]


def run_draft(args) -> int:
    context = Context(args)
    outcome, _ = draft_room(context, args.room, context.overlay(), args.out_dir)
    print(review(outcome), end="")
    print(f"wrote {(args.out_dir / context.name(args.room)).relative_to(ROOT)} and its review")
    return 0 if outcome.check.passed else 1


def run_batch(args) -> int:
    rooms = list(dict.fromkeys(args.rooms + (rect_rooms(args.rect) if args.rect else [])))
    if not rooms:
        raise DraftError("name rooms or --rect")
    context = Context(args)
    overlay = context.overlay(hidden={context.name(room) for room in rooms})
    order = dependency_order(rooms, overlay.authored(), context.grid)
    lines, failed = [SUMMARY_HEADER], 0
    for room in order:
        outcome, overlay = draft_room(context, room, overlay, args.out_dir)
        lines.append(summary_line(outcome))
        failed += not outcome.check.passed
        print(lines[-1], flush=True)
    before = checker.spawn_reach(context.overlay(), context.grid)
    after = checker.spawn_reach(overlay, context.grid)
    if after is None:
        lines.append(f"spawn reach: the New Game spawn is not on map ${context.map:02x}")
    else:
        lines.append(f"spawn reach: {len(before)} rooms committed, {len(after)} with the drafts; drafted "
                     f"rooms reached {sum(room in after for room in order)}/{len(order)}; newly reached "
                     + " ".join(f"({x},{y})" for x, y in sorted(after - before, key=lambda r: (r[1], r[0]))))
    print(lines[-1])
    if args.app_gate:
        ok, text = checker.app_gate(overlay, context.rom_path)
        lines.append(f"App reach gate over all {len(order)} drafts: {'PASS' if ok else 'FAIL'} {text}")
        failed += not ok
        print(lines[-1])
    report = args.out_dir / "batch-summary.tsv"
    report.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"order: {' '.join(f'({x},{y})' for x, y in order)}; wrote {report.relative_to(ROOT)}")
    return 1 if failed else 0


def run_check(args) -> int:
    context = Context(args)
    check, result = check_room(context, args.room, context.overlay())
    judged, over = agreement(context, args.room, result)
    ffa = ffa_comparison(context, args.room)
    print(f"room ({args.room[0]},{args.room[1]}): "
          f"{'PASS' if check.passed else f'FAIL ({len(check.violations)} violations)'}; "
          f"AoM {judged} judged, {over} over; vs FFA land "
          + ", ".join(f"{key} {value}" for key, value in ffa.items()))
    for text in check.violations[:CHECK_LISTED]:
        print(f"  violation: {text}")
    if len(check.violations) > CHECK_LISTED:
        print(f"  ... {len(check.violations) - CHECK_LISTED} more")
    for opening in check.openings:
        print(f"  {opening.label()} {opening.status}")
    return 0 if check.passed else 1


def run_promote(args) -> int:
    # Neighbouring drafts constrain each other's seams, so a set is checked and copied as one.
    context = Context(args)
    names = [context.name(room) for room in args.rooms]
    overlay = context.overlay(hidden=set(names))
    copies = []
    for room, name in zip(args.rooms, names):
        source = (args.out_dir / name).resolve()
        destination = ROOT / checker.TERRAIN_DIR / name
        if not source.is_file():
            raise DraftError(f"no draft at {source.relative_to(ROOT)}; run draft first")
        if destination.exists() and not args.replace:
            raise DraftError(f"{destination.relative_to(ROOT)} is committed; pass --replace to overwrite it")
        overlay = overlay.with_draft(room, source.read_text(encoding="utf-8"))
        copies.append((source, destination))
    for room in args.rooms:
        check, _ = check_room(context, room, overlay)
        if not check.passed:
            raise DraftError(f"the {context.name(room)} draft fails against the current tree: "
                             + "; ".join(check.violations))
    ok, gate = checker.app_gate(overlay, context.rom_path)
    if not ok:
        raise DraftError(f"the App reach gate fails with the drafts: {gate}")
    for source, destination in copies:
        shutil.copyfile(source, destination)
        print(f"promoted {source.relative_to(ROOT)} -> {destination.relative_to(ROOT)}")
    print(gate)
    return 0


def run_surfaces(args) -> int:
    registration = cache.registration(args.map)
    prefix = f"{args.map:02x}-"
    rooms = list(args.rooms)
    if args.all:
        rooms += [(int(path.stem[3:5], 16), int(path.stem[6:8], 16))
                  for path in sorted((ROOT / checker.TERRAIN_DIR).glob(f"{prefix}??-??.terrain"))]
    if not rooms:
        raise DraftError("name rooms or pass --all")
    for room in rooms:
        path = ROOT / checker.TERRAIN_DIR / checker.room_name(args.map, room)
        if not path.is_file():
            raise DraftError(f"{path.relative_to(ROOT)} is not committed")
        text = path.read_text(encoding="utf-8")
        updated = surfaces.with_rows(text, surfaces.room_rows(registration, room))
        if updated != text:
            path.write_text(updated, encoding="utf-8")
        print(f"{'wrote' if updated != text else 'kept'} {path.relative_to(ROOT)}")
    return 0


def mask_module(context: Context, rooms: list[tuple[int, int]]) -> str:
    """Lua rows of AoM walkability ('#' walkable, '.' blocked), one string per z row."""
    lines = ["-- AoM-walkable cells of the masked rooms: tools/room_draft.py mask regenerates this.",
             "return {"]
    for room in rooms:
        context.cover(room)
        lines.append(f"    {{ x = {room[0]}, z = {room[1]}, rows = {{")
        for z in range(ROOM_H):
            row = "".join("#" if context.walkable((room[0] * ROOM_W + x, room[1] * ROOM_H + z)) else "."
                          for x in range(ROOM_W))
            lines.append(f'        "{row}",')
        lines.append("    } },")
    lines.append("}")
    return "\n".join(lines) + "\n"


def run_mask(args) -> int:
    if args.map != 0x00:
        raise DraftError("the App reach test's masks are map $00 rooms")
    PILOT_MASKS.write_text(mask_module(Context(args), args.rooms), encoding="utf-8")
    print(f"wrote {PILOT_MASKS.relative_to(ROOT)} for {len(args.rooms)} room(s)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--map", type=map_arg, default=0x00, help="FFA map, hex (default 00)")
    parser.add_argument("--cache", type=pathlib.Path, help="default: the map's registered cache")
    parser.add_argument("--rom", help="FFA ROM (else $FFA_ROM, else the FFA-Disassembly rom.gb)")
    parser.add_argument("--out-dir", type=pathlib.Path, default=OUT_DIR)
    commands = parser.add_subparsers(dest="command")
    draft = commands.add_parser("draft", help="draft and check one room")
    draft.add_argument("room", type=point_arg)
    batch = commands.add_parser("batch", help="draft rooms in dependency order")
    batch.add_argument("rooms", nargs="*", type=point_arg)
    batch.add_argument("--rect", help="X0,Y0:X1,Y1 inclusive")
    batch.add_argument("--app-gate", action="store_true", help="run the App reach test over the drafts")
    check = commands.add_parser("check", help="check a committed room")
    check.add_argument("room", type=point_arg)
    promote = commands.add_parser("promote", help="copy checked drafts into data/diorama/terrain")
    promote.add_argument("rooms", type=point_arg, nargs="+")
    promote.add_argument("--replace", action="store_true")
    mask = commands.add_parser("mask", help="regenerate the App reach test's AoM walkability masks")
    mask.add_argument("rooms", nargs="+", type=point_arg)
    surface = commands.add_parser("surfaces", help="rewrite the AoM surface rows of committed rooms")
    surface.add_argument("rooms", nargs="*", type=point_arg)
    surface.add_argument("--all", action="store_true", help="every committed room of the map")
    args = parser.parse_args()
    args.out_dir = args.out_dir.resolve()
    if args.command is None and not args.selftest:
        parser.error("choose draft, batch, check, promote, mask or surfaces")
    try:
        if args.selftest:
            import room_draft_selftest
            return room_draft_selftest.run()
        return {"draft": run_draft, "batch": run_batch, "check": run_check,
                "promote": run_promote, "mask": run_mask, "surfaces": run_surfaces}[args.command](args)
    except (OSError, RomError, DraftError, checker.CheckError, cache.CacheError,
            reference.RoomReferenceError, reference.plateaus.PlateauError, surfaces.SurfaceError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
