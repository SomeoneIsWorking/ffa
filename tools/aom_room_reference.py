#!/usr/bin/env python3
"""Per-room AoM height reference for hand-authoring terrain of any registered map.

    uv run --frozen python tools/aom_room_reference.py room 3,7       # report, draft, preview
    uv run --frozen python tools/aom_room_reference.py compare        # every authored room
    uv run --frozen python tools/aom_room_reference.py compare 3,6 3,7
    uv run --frozen python tools/aom_room_reference.py --map 0e room 0,1
    uv run --frozen python tools/aom_room_reference.py tolerance      # re-derive the tolerance
    uv run --frozen python tools/aom_room_reference.py --selftest     # cache-free

`--map` (hex, default 00) picks the FFA map and so its AoM registration
(tools/aom_world_cache.py REGISTRATIONS). `room X,Y` writes under scratch/aom-reference/: a per-cell report (AoM floor median, spread and
sample count in cell units, FFA metatile and land class), a draft `level-row` grid in the exact
.terrain syntax, and a preview PNG of the FFA room art beside AoM's height map in both frames. The
draft is a suggestion for a human; this tool never writes data/.

`compare` reads the authored floor through the shipping parser (love/world/terrain.lua, via
luajit) at every cell centre and reports authored level minus AoM median, in the world frame by
default. It exits 1 when a judged cell differs by more than TOLERANCE.

Heights are AoM's room-owned collision floors sampled at 16 per cell (one sample per Game Boy
pixel, the world's 1/16 lattice) in two frames. `source` projects each floor into FFA's picture
(`source_z = world_z - level`, the highest floor wins): the height of the surface FFA draws at that
cell, the frame `00.plateau-heights` was calibrated in. `world` is the highest floor at the cell's
own map position: where AoM puts geometry, which is where an unshifted `level-row` cell sits. They
agree on flat ground and part where AoM's raised surfaces hide the floor behind them. The cache
decode and sampling are tools/aom_world_cache.py. Needs the private cache, so it is a maintainer
command, not a gate.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import statistics
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools" / "extract"))

import aom_world_cache as cache                                         # noqa: E402
import check_plateau_heights as plateaus                                # noqa: E402
from contact_sheet import point_arg, room_grid                          # noqa: E402
from dump_room import render_room, write_png                            # noqa: E402
from ffa_rom import (Rom, RomError, map_arg, read_map_headers, read_map_rooms,  # noqa: E402
                     read_metatiles)
from ffa_room_cells import LAND_LABELS, land_class                      # noqa: E402

OUT_DIR = ROOT / "scratch/aom-reference"
PER_CELL = 16
SAMPLES_PER_CELL = PER_CELL * PER_CELL
# A cell is judged only when AoM floor covers at least half of it; a thinner cover is a rim or wall
# edge whose authored side is a staging choice.
MIN_COVERAGE = SAMPLES_PER_CELL // 2
# Whole-level authoring rounds to the nearest cell. Every judged cell of 13 of the 14 calibrated
# plateaus is within it in the source frame (`tolerance`); the 14th is a terraced corner authored
# flat. In the world frame all judged cells of the AoM-staged rooms (7,5) and (7,6) are within it.
TOLERANCE = 0.5
ROOM_W, ROOM_H = cache.ROOM_CELLS_W, cache.ROOM_CELLS_H
FRAMES = ("source", "world")


class RoomReferenceError(ValueError):
    """A reason no reference could be produced."""


class CellReference:
    """AoM's visible floor samples and visual-surface samples inside one FFA cell, lattice units."""

    __slots__ = ("floor", "visual")

    def __init__(self, floor: list[int], visual: list[int]) -> None:
        self.floor, self.visual = floor, visual

    @property
    def count(self) -> int:
        return len(self.floor)

    @property
    def median(self) -> float | None:
        return statistics.median(self.floor) / PER_CELL if self.floor else None

    @property
    def spread(self) -> float | None:
        return (max(self.floor) - min(self.floor)) / PER_CELL if self.floor else None

    @property
    def visual_median(self) -> float | None:
        return statistics.median(self.visual) / PER_CELL if self.visual else None

    @property
    def judged(self) -> bool:
        return self.count >= MIN_COVERAGE


def heights_by_sample(projected: dict[int, set[tuple[int, int]]]) -> dict[tuple[int, int], int]:
    return {sample: level for level, samples in projected.items() for sample in samples}


def sample_columns(rooms: list[cache.CacheRoom], grid: tuple[int, int], columns: set[int], with_visual: bool) \
        -> tuple[dict[str, dict[tuple[int, int], int]], dict[tuple[int, int], int]]:
    """Floor height per lattice sample in both frames (and the visual surface) for room columns.

    The source projection only moves samples along z, so a column of rooms is self-contained.
    """
    selected = [room for room in rooms if room.x in columns]
    floors, _, rejected = cache.rasterize_floors(selected, grid, PER_CELL)
    if rejected:
        raise RoomReferenceError(f"{rejected} floor samples fell outside their own room")
    projected, _, _ = cache.visible_source_floors(floors, grid, PER_CELL)
    world: dict[tuple[int, int], int] = {}
    for level, samples in floors.items():
        for sample in samples:
            if sample not in world or world[sample] < level:
                world[sample] = level
    visual = {}
    if with_visual:
        visual = heights_by_sample(cache.visual_source_heights(selected, grid, PER_CELL)[0])
    return {"source": heights_by_sample(projected), "world": world}, visual


def cell_reference(floor: dict, visual: dict, cell_x: int, cell_z: int) -> CellReference:
    samples = [(cell_x * PER_CELL + dx, cell_z * PER_CELL + dz)
               for dz in range(PER_CELL) for dx in range(PER_CELL)]
    return CellReference([floor[s] for s in samples if s in floor],
                         [visual[s] for s in samples if s in visual])


def room_reference(floor: dict, visual: dict, room_x: int, room_y: int) -> list[list[CellReference]]:
    return [[cell_reference(floor, visual, room_x * ROOM_W + x, room_y * ROOM_H + z)
             for x in range(ROOM_W)] for z in range(ROOM_H)]


def fmt(value: float | None) -> str:
    return "--" if value is None else f"{value:g}"


def label(value: float | None) -> str:
    return "--" if value is None else f"{round(value, 1):g}"


def draft_rows(reference: list[list[CellReference]], quantum: float) -> list[str]:
    """`level-row` lines: judged cells snap to `quantum`; thinner AoM cover is left as `.`."""
    rows = []
    for z, cells in enumerate(reference):
        tokens = [f"{round(cell.median / quantum) * quantum:g}" if cell.judged else "."
                  for cell in cells]
        rows.append(f"level-row {z}  " + " ".join(tokens))
    return rows


# ---- FFA side ----------------------------------------------------------------------------------

class FfaRoom:
    __slots__ = ("tiles", "words", "rows")

    def __init__(self, tiles: list[int], words: list[int], rows: list[bytes]) -> None:
        self.tiles, self.words, self.rows = tiles, words, rows


def read_ffa_room(rom: Rom, map_index: int, room_x: int, room_y: int) -> FfaRoom:
    header = read_map_headers(rom)[map_index]
    metatiles = read_metatiles(rom, header)
    tiles = room_grid(rom, header, read_map_rooms(rom, header), room_x, room_y)
    words = [metatiles[tile].attr_a | metatiles[tile].attr_b << 8 for tile in tiles]
    return FfaRoom(tiles, words, render_room(rom, header, metatiles, tiles))


# ---- report, draft, preview ----------------------------------------------------------------------

def room_report(registration: cache.Registration, room_x: int, room_y: int, references: dict, ffa: FfaRoom,
                digest: str) -> str:
    lines = [f"# AoM reference for FFA map ${registration.ffa_map:02x} room ({room_x},{room_y}); "
             f"{registration.rooms[(room_x, room_y)].label()}, cache "
             f"sha256 {digest[:16]}..., {PER_CELL} samples per cell edge.",
             "# Heights are cell units: collision-floor median, spread (max-min) and sample count "
             f"out of {SAMPLES_PER_CELL} per frame; 'visual' is AoM's projected visual surface.",
             f"# A cell is judged when count >= {MIN_COVERAGE}. FFA land: "
             + "; ".join(f"${value:02x} {text}" for value, text in sorted(LAND_LABELS.items())),
             "x\tz\tffa_metatile\tffa_land\tsource_median\tsource_spread\tsource_count\t"
             "world_median\tworld_spread\tworld_count\tvisual_median"]
    for z in range(ROOM_H):
        for x in range(ROOM_W):
            index = z * ROOM_W + x
            source, world = references["source"][z][x], references["world"][z][x]
            lines.append(f"{x}\t{z}\t${ffa.tiles[index]:02x}\t{land_class(ffa.words[index])}\t"
                         f"{fmt(source.median)}\t{fmt(source.spread)}\t{source.count}\t"
                         f"{fmt(world.median)}\t{fmt(world.spread)}\t{world.count}\t"
                         f"{fmt(source.visual_median)}")
    for frame in FRAMES:
        lines.append("")
        lines.append(f"# {frame} median grid (-- = no AoM floor; * = under half covered)")
        for cells in references[frame]:
            lines.append("#  " + " ".join(
                f"{label(cell.median) + ('' if cell.judged or cell.median is None else '*'):>6}"
                for cell in cells))
    lines.append("# FFA land grid (o open, h half, # door-dependent/blocked)")
    for z in range(ROOM_H):
        lines.append("#  " + " ".join(
            {"open": "o", "half": "h", "door": "#"}[land_class(ffa.words[z * ROOM_W + x])]
            for x in range(ROOM_W)))
    return "\n".join(lines) + "\n"


def draft_document(map_index: int, room_x: int, room_y: int, reference, ffa: FfaRoom, quantum: float,
                   frame: str) -> str:
    lines = [f"# DRAFT from tools/aom_room_reference.py for map ${map_index:02x} room ({room_x},{room_y}).",
             f"# A suggestion only: AoM {frame}-frame medians snapped to "
             f"{quantum:g} cell; '.' is wall or under-half AoM cover.",
             "# FFA collision is the walkability authority; make every '#' cell below unreachable "
             "by level or prop.",
             *draft_rows(reference, quantum),
             "# FFA land (o open, h half, # blocked):"]
    for z in range(ROOM_H):
        lines.append("#   " + " ".join(
            {"open": "o", "half": "h", "door": "#"}[land_class(ffa.words[z * ROOM_W + x])]
            for x in range(ROOM_W)))
    return "\n".join(lines) + "\n"


# 3x5 glyphs for the labels the preview needs.
GLYPHS = {
    "0": "111101101101111", "1": "010110010010111", "2": "111001111100111",
    "3": "111001111001111", "4": "101101111001001", "5": "111100111001111",
    "6": "111100111101111", "7": "111001001001001", "8": "111101111101111",
    "9": "111101111001111", "-": "000000111000000", ".": "000000000000010",
}
HEIGHT_STOPS = ((-2.0, (40, 60, 160)), (0.0, (60, 150, 90)), (3.0, (200, 200, 70)),
                (6.0, (220, 120, 50)), (10.0, (200, 60, 160)), (14.0, (250, 250, 250)))
NO_FLOOR = (30, 30, 30)
GRID = (0, 0, 0)
BLOCKED_TINT = (220, 40, 40)


def height_colour(level: float) -> tuple[int, int, int]:
    if level <= HEIGHT_STOPS[0][0]:
        return HEIGHT_STOPS[0][1]
    for (low, low_rgb), (high, high_rgb) in zip(HEIGHT_STOPS, HEIGHT_STOPS[1:]):
        if level <= high:
            t = (level - low) / (high - low)
            return tuple(round(a + (b - a) * t) for a, b in zip(low_rgb, high_rgb))
    return HEIGHT_STOPS[-1][1]


class Canvas:
    def __init__(self, width: int, height: int) -> None:
        self.width, self.height = width, height
        self.pixels = [[(255, 255, 255)] * width for _ in range(height)]

    def put(self, x: int, y: int, rgb) -> None:
        if 0 <= x < self.width and 0 <= y < self.height:
            self.pixels[y][x] = rgb

    def text(self, x: int, y: int, label: str, rgb, scale: int) -> None:
        for index, char in enumerate(label):
            bits = GLYPHS.get(char)
            if bits is None:
                continue
            for bit, on in enumerate(bits):
                if on == "1":
                    for dy in range(scale):
                        for dx in range(scale):
                            self.put(x + index * 4 * scale + (bit % 3) * scale + dx,
                                     y + (bit // 3) * scale + dy, rgb)

    def rows(self) -> list[bytes]:
        return [b"".join(bytes(rgb) for rgb in row) for row in self.pixels]


def preview(references: dict, ffa: FfaRoom, floors: dict, room_x: int, room_y: int,
            scale: int) -> Canvas:
    """FFA art with blocked cells tinted, then AoM's per-pixel floor height in each frame."""
    panel_w, panel_h, gap = ROOM_W * 16 * scale, ROOM_H * 16 * scale, 8
    offsets = [index * (panel_w + gap) for index in range(1 + len(FRAMES))]
    canvas = Canvas(offsets[-1] + panel_w, panel_h)
    for py in range(ROOM_H * 16):
        for px in range(ROOM_W * 16):
            word = ffa.words[(py // 16) * ROOM_W + px // 16]
            art = tuple(ffa.rows[py][px * 3:px * 3 + 3])
            if land_class(word) != "open":
                art = tuple((a * 3 + b * 2) // 5 for a, b in zip(art, BLOCKED_TINT))
            sample = (room_x * ROOM_W * 16 + px, room_y * ROOM_H * 16 + py)
            colours = [art]
            for frame in FRAMES:
                level = floors[frame].get(sample)
                colours.append(NO_FLOOR if level is None else height_colour(level / PER_CELL))
            for offset, colour in zip(offsets, colours):
                for dy in range(scale):
                    for dx in range(scale):
                        canvas.put(offset + px * scale + dx, py * scale + dy, colour)
    for offset in offsets:
        for x in range(ROOM_W + 1):
            for y in range(panel_h):
                canvas.put(offset + min(x * 16 * scale, panel_w - 1), y, GRID)
        for z in range(ROOM_H + 1):
            for x in range(panel_w):
                canvas.put(offset + x, min(z * 16 * scale, panel_h - 1), GRID)
    for offset, frame in zip(offsets[1:], FRAMES):
        for z, cells in enumerate(references[frame]):
            for x, cell in enumerate(cells):
                colour = (0, 0, 0) if cell.judged else (255, 255, 255)
                canvas.text(offset + x * 16 * scale + 3, z * 16 * scale + 4, label(cell.median),
                            colour, 2)
    return canvas


# ---- authored floors through the shipping parser -----------------------------------------------

LUA_FLOORS = r"""
package.path = "./?.lua;./?/init.lua;" .. package.path
local Terrain = require("love.world.terrain")
local fs = {
    read = function(_, path) local f = assert(io.open(path, "rb")); local d = f:read("*a"); f:close(); return d end,
    exists = function(_, path) local f = io.open(path, "rb"); if f then f:close() end; return f ~= nil end,
    list = function(_, path)
        local items, pipe = {}, assert(io.popen("ls " .. path))
        for line in pipe:lines() do items[#items + 1] = line end
        pipe:close()
        return items
    end,
}
local world = Terrain.from_filesystem(fs, "data/diorama/terrain", MAP)
for key in pairs(world.rooms) do io.write("room ", key, "\n") end
for line in io.lines() do
    local x, z = line:match("^(%S+) (%S+)$")
    local level = world:floor_at({ x = tonumber(x), z = tonumber(z) })
    io.write("floor ", x, " ", z, " ", level and string.format("%.17g", level) or "nil", "\n")
end
"""


def authored_floors(map_index: int, queries: list[tuple[float, float]]) \
        -> tuple[list[tuple[int, int]], dict[tuple[float, float], float | None]]:
    """(authored rooms, floor_at per query point) of one map, answered by love/world/terrain.lua."""
    luajit = shutil.which("luajit")
    if luajit is None:
        raise RoomReferenceError("luajit is not installed (Fedora: sudo dnf install luajit; "
                                 "Debian/Ubuntu: sudo apt install luajit; macOS: brew install luajit)")
    result = subprocess.run([luajit, "-e", f"MAP = {map_index}", "-e", LUA_FLOORS], cwd=ROOT, check=False, text=True,
                            capture_output=True,
                            input="".join(f"{x!r} {z!r}\n" for x, z in queries))
    if result.returncode != 0:
        raise RoomReferenceError(f"love/world/terrain.lua refused the authored terrain: "
                                 f"{result.stderr.strip()}")
    rooms, floors = [], {}
    for line in result.stdout.splitlines():
        kind, *fields = line.split()
        if kind == "room":
            room_x, room_y = (int(value, 16) for value in fields[0].split("-"))
            rooms.append((room_x, room_y))
        else:
            floors[(float(fields[0]), float(fields[1]))] = \
                None if fields[2] == "nil" else float(fields[2])
    return sorted(rooms), floors


def authored_rooms(map_index: int) -> list[tuple[int, int]]:
    return authored_floors(map_index, [])[0]


class RoomComparison:
    __slots__ = ("room", "cells", "judged", "over", "deltas", "unjudged_floor", "no_authored")

    def __init__(self, room: tuple[int, int]) -> None:
        self.room, self.cells = room, []
        self.judged = self.over = self.unjudged_floor = self.no_authored = 0
        self.deltas: list[float] = []


def compare_room(room: tuple[int, int], reference, floors: dict) -> RoomComparison:
    result = RoomComparison(room)
    for z, cells in enumerate(reference):
        for x, cell in enumerate(cells):
            authored = floors[(room[0] * ROOM_W + x + 0.5, room[1] * ROOM_H + z + 0.5)]
            delta = None
            if authored is None:
                result.no_authored += 1
            elif not cell.judged:
                result.unjudged_floor += 1
            else:
                delta = authored - cell.median
                result.judged += 1
                result.deltas.append(delta)
                result.over += abs(delta) > TOLERANCE
            result.cells.append((x, z, authored, cell, delta))
    return result


def cell_centres(rooms: list[tuple[int, int]]) -> list[tuple[float, float]]:
    return [(room_x * ROOM_W + x + 0.5, room_y * ROOM_H + z + 0.5)
            for room_x, room_y in rooms for z in range(ROOM_H) for x in range(ROOM_W)]


# ---- commands ------------------------------------------------------------------------------------

def load_cache(registration: cache.Registration, path: pathlib.Path | None) -> tuple[str, list[cache.CacheRoom]]:
    for wanted in [path] if path else [registration.cache_path(aom_map) for aom_map in registration.aom_maps]:
        if not wanted.is_file():
            raise RoomReferenceError(f"no private AoM world cache at {wanted}. Build it from the player's "
                                     f"own AoM archive with tools/aom_world_import.py; nothing was measured")
    return cache.read_registered_cache(registration, path)


def load_rom(explicit: str | None) -> Rom:
    path = plateaus.resolve_ffa_rom(explicit)
    if path is None or not path.is_file():
        raise RoomReferenceError("no FFA ROM (checked --rom, $FFA_ROM, "
                                 "third_party/FFA-Disassembly/rom.gb)")
    return Rom(path.read_bytes())


def run_room(args) -> int:
    room_x, room_y = args.room
    registration = cache.registration(args.map)
    if args.room not in registration.rooms:
        raise RoomReferenceError(f"room ({room_x},{room_y}) has no AoM window registered for map "
                                 f"${args.map:02x} ({registration.label()})")
    digest, rooms = load_cache(registration, args.cache)
    ffa = read_ffa_room(load_rom(args.rom), args.map, room_x, room_y)
    floors, visual = sample_columns(rooms, registration.grid, {room_x}, with_visual=True)
    references = {frame: room_reference(floors[frame], visual, room_x, room_y) for frame in FRAMES}
    reference = references[args.frame]
    stem = args.out_dir / f"{args.map:02x}-{room_x:02x}-{room_y:02x}"
    stem.parent.mkdir(parents=True, exist_ok=True)
    report = pathlib.Path(f"{stem}.report.tsv")
    draft = pathlib.Path(f"{stem}.suggest.terrain")
    image = pathlib.Path(f"{stem}.preview.png")
    report.write_text(room_report(registration, room_x, room_y, references, ffa, digest), encoding="utf-8")
    draft.write_text(draft_document(args.map, room_x, room_y, reference, ffa, args.quantum, args.frame),
                     encoding="utf-8")
    canvas = preview(references, ffa, floors, room_x, room_y, args.scale)
    write_png(image, canvas.rows(), canvas.width, canvas.height)
    judged = sum(cell.judged for cells in reference for cell in cells)
    walls = sum(cell.count == 0 for cells in reference for cell in cells)
    print(f"room ({room_x},{room_y}), {args.frame} frame: {judged}/80 cells judged "
          f"(>= {MIN_COVERAGE} floor samples), {walls} with no AoM floor")
    print("\n".join(draft_rows(reference, args.quantum)))
    for path in (report, draft, image):
        print(f"wrote {path.relative_to(ROOT)}")
    return 0


def run_compare(args) -> int:
    registration = cache.registration(args.map)
    rooms = authored_rooms(args.map)
    if args.rooms:
        missing = [room for room in args.rooms if room not in rooms]
        if missing:
            raise RoomReferenceError(f"no authored terrain for {missing}")
        rooms = sorted(args.rooms)
    _, cache_rooms = load_cache(registration, args.cache)
    heights, visual = sample_columns(cache_rooms, registration.grid, {room_x for room_x, _ in rooms},
                                     with_visual=False)
    _, floors = authored_floors(args.map, cell_centres(rooms))
    results = [compare_room(room, room_reference(heights[args.frame], visual, *room), floors)
               for room in rooms]
    lines = ["room\tjudged\tover\tmax_abs\tmean_delta\tunder_half_aom\tno_authored_floor"]
    detail = ["room_x\troom_y\tx\tz\tauthored\taom_median\taom_spread\taom_count\tdelta\tover"]
    for result in results:
        deltas = result.deltas
        lines.append(f"({result.room[0]},{result.room[1]})\t{result.judged}\t{result.over}\t"
                     f"{max(map(abs, deltas)) if deltas else 0:g}\t"
                     f"{statistics.fmean(deltas) if deltas else 0:+.2f}\t"
                     f"{result.unjudged_floor}\t{result.no_authored}")
        for x, z, authored, cell, delta in result.cells:
            detail.append(f"{result.room[0]}\t{result.room[1]}\t{x}\t{z}\t{fmt(authored)}\t"
                          f"{fmt(cell.median)}\t{fmt(cell.spread)}\t{cell.count}\t"
                          f"{'' if delta is None else f'{delta:+g}'}\t"
                          f"{'yes' if delta is not None and abs(delta) > TOLERANCE else ''}")
    judged = sum(result.judged for result in results)
    over = sum(result.over for result in results)
    within = [result for result in results if result.judged and not result.over]
    lines.append(f"total\t{judged}\t{over}\t\t\t"
                 f"{sum(r.unjudged_floor for r in results)}\t{sum(r.no_authored for r in results)}")
    args.out_dir.mkdir(parents=True, exist_ok=True)
    summary = args.out_dir / f"compare-{args.map:02x}-{args.frame}.tsv"
    cells = args.out_dir / f"compare-{args.map:02x}-{args.frame}-cells.tsv"
    summary.write_text("\n".join(lines) + "\n", encoding="utf-8")
    cells.write_text("\n".join(detail) + "\n", encoding="utf-8")
    print("\n".join(lines))
    print(f"{args.frame} frame, {len(results)} authored rooms; {judged} judged cells, {over} "
          f"({100 * over / max(judged, 1):.1f}%) differ from the AoM median by more than "
          f"{TOLERANCE:g} cell; {len(within)} rooms have every judged cell within tolerance")
    print(f"wrote {summary.relative_to(ROOT)} and {cells.name}")
    print("scope: reference only. Authored rooms are hand-staged; a difference is a question for "
          "the author, never an automatic rewrite.")
    return 1 if over else 0


def run_tolerance(args) -> int:
    """Per-cell AoM median against the authored height inside each calibrated plateau component."""
    if args.map != 0x00:
        raise RoomReferenceError("the calibrated plateaus are map $00's")
    registration = cache.registration(args.map)
    rom = load_rom(args.rom)
    _, rooms = load_cache(registration, args.cache)
    anchors = plateaus.parse_plateau_heights(plateaus.PLATEAU_PATH.read_text(encoding="utf-8"),
                                             plateaus.PLATEAU_PATH.name)
    grid = plateaus.decode_map_grid(rom, args.map)
    labels, _ = plateaus.label_horizontal_components(grid, plateaus.transition_metatiles(
        read_metatiles(rom, read_map_headers(rom)[args.map]), plateaus.CLASS_DEF, plateaus.SLOPE_DEF))
    authored = {labels[z][x]: height for x, z, height in anchors}
    heights, visual = sample_columns(rooms, registration.grid, set(range(registration.grid[0])),
                                     with_visual=False)
    floor = heights["source"]
    per_component: dict[int, list[float]] = {component: [] for component in authored}
    for z, row in enumerate(labels):
        for x, component in enumerate(row):
            if component in authored:
                cell = cell_reference(floor, visual, x, z)
                if cell.judged:
                    per_component[component].append(abs(cell.median - authored[component]))
    print(f"judged cells (>= {MIN_COVERAGE} samples) inside the {len(authored)} calibrated plateau "
          f"components; |authored - per-cell source-frame AoM median| in cells:")
    for component, deltas in sorted(per_component.items()):
        over = sum(delta > TOLERANCE for delta in deltas)
        print(f"  component {component:2d} height {authored[component]:g}: {len(deltas):3d} cells, "
              f"max {max(deltas, default=0):g}, {over} over {TOLERANCE:g}")
    every = [delta for deltas in per_component.values() for delta in deltas]
    clean = [component for component, deltas in per_component.items()
             if all(delta <= TOLERANCE for delta in deltas)]
    print(f"{len(clean)}/{len(authored)} components keep every judged cell within {TOLERANCE:g}; "
          f"{sum(delta <= TOLERANCE for delta in every)}/{len(every)} cells overall")
    return 0


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    # One room whose collision is a flat floor at height 2 over cells x 0..2, z 2..4 of room (0,0).
    # Projected into the source picture it covers source rows 0..2, the authored convention.
    quad = ((0.0, 2.0, 2.0), (3.0, 2.0, 2.0), (3.0, 2.0, 5.0), (0.0, 2.0, 5.0))
    triangles = [(*quad[0], *quad[1], *quad[2], cache.FLOOR_MASK),
                 (*quad[0], *quad[2], *quad[3], cache.FLOOR_MASK)]
    room = cache.CacheRoom(0, 0, [], triangles)
    heights, visual = sample_columns([room], (1, 1), {0}, with_visual=False)
    reference = room_reference(heights["source"], visual, 0, 0)
    world = room_reference(heights["world"], visual, 0, 0)
    check(world[2][0].median == 2.0 and world[0][0].count == 0 and world[4][2].judged,
          "the world frame keeps the floor at its own rows 2..4")
    top = reference[0][0]
    check(top.count == SAMPLES_PER_CELL and top.median == 2.0 and top.spread == 0.0 and top.judged,
          "a flat floor at height 2 projects onto source row 0 with a full cell of samples")
    check(reference[3][0].count == 0 and reference[0][3].count == 0,
          "cells outside the projected floor have no samples")
    rows = draft_rows(reference, 1.0)
    check(rows[0] == "level-row 0  2 2 2 . . . . . . ." and rows[3].endswith(". . . . . . . . . ."),
          f"the draft uses the .terrain syntax and leaves uncovered cells open: {rows[0]!r}")
    check(len(rows) == ROOM_H and all(len(row.split()) == ROOM_W + 2 for row in rows),
          "the draft has 8 rows of 10 cells")
    check(land_class(0x0530) == "open" and land_class(0x0400) == "door"
          and land_class(0x0410) == "half" and land_class(0x0620) == "half",
          "FFA land classes follow collision_classes' .land field")
    floors = {(x + 0.5, z + 0.5): (2.0 if z <= 2 else 0.0) for z in range(ROOM_H) for x in range(ROOM_W)}
    floors[(0.5, 0.5)] = 3.0
    floors[(1.5, 0.5)] = 2.5
    floors[(9.5, 7.5)] = None
    result = compare_room((0, 0), reference, floors)
    check(result.judged == 9 and result.over == 1 and result.deltas[:3] == [1.0, 0.5, 0.0]
          and result.no_authored == 1 and result.unjudged_floor == 70,
          f"compare judges covered cells only and counts {TOLERANCE:g} as within tolerance")
    in_world = compare_room((0, 0), world, floors)
    check(in_world.judged == 9 and in_world.deltas[:3] == [0.0, 0.0, 0.0] and in_world.over == 6,
          "the world frame judges the floor's own rows, where row 3 and 4 are authored 0")
    check(height_colour(-5.0) == HEIGHT_STOPS[0][1] and height_colour(99.0) == HEIGHT_STOPS[-1][1],
          "the height ramp clamps at both ends")
    canvas = Canvas(12, 6)
    canvas.text(0, 0, "2.5", (0, 0, 0), 1)
    check(canvas.pixels[0][0] == (0, 0, 0) and canvas.pixels[4][5] == (0, 0, 0)
          and len(canvas.rows()[0]) == 36, "labels draw into an RGB row buffer")
    print(f"aom room reference selftest: {checks}/{checks} checks passed (projection, coverage, "
          f"draft syntax, FFA land class, tolerance edge, preview canvas)")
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
    room = commands.add_parser("room", help="report, draft and preview for one room")
    room.add_argument("room", type=point_arg, help="X,Y room in decimal")
    room.add_argument("--quantum", type=float, default=1.0,
                      help="draft level step in cells (default 1, whole levels)")
    room.add_argument("--scale", type=int, default=3)
    room.add_argument("--frame", choices=FRAMES, default="world",
                      help="frame the draft is taken from (default world, where level-row cells "
                           "sit; source is the frame for projection=source supports)")
    compare = commands.add_parser("compare", help="authored level vs AoM median per cell")
    compare.add_argument("--frame", choices=FRAMES, default="world",
                         help="world (default) for level-row cells; source for projected supports")
    compare.add_argument("rooms", nargs="*", type=point_arg, help="X,Y rooms; default all authored")
    commands.add_parser("tolerance", help="per-cell spread inside the 14 calibrated plateaus")
    args = parser.parse_args()
    args.out_dir = args.out_dir.resolve()
    if args.selftest:
        return selftest()
    if args.command is None:
        parser.error("choose room, compare or tolerance")
    try:
        return {"room": run_room, "compare": run_compare, "tolerance": run_tolerance}[
            args.command](args)
    except (OSError, RomError, RoomReferenceError, cache.CacheError, plateaus.PlateauError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
