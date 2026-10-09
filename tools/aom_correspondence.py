#!/usr/bin/env python3
"""Census of which AoM room window models each FFA room, from door evidence and room shape.

    uv run --frozen python tools/aom_correspondence.py write     # regenerate docs/aom-correspondence.md
    uv run --frozen python tools/aom_correspondence.py check     # the committed table is current and
                                                                 # every registration is proven
    uv run --frozen python tools/aom_correspondence.py --selftest

Inputs are the player's FFA ROM, read through the shipping Lua decoders
(tools/aom_correspondence_probe.lua: every used room and every `$F3`/`$F4` its touch, entry, exit,
all-defeated and door stories reach), and the private AoM outputs of tools/aom_world_import.py
(M####.aomlinks.json: each room's size and its event boxes with their room loads; M####.aomworld:
collision). The output names only maps, rooms, offsets, cells and script/box names.

A window is an AoM map, room and the room-local AoM cell FFA cell (0, 0) lies on (RoomSource).

- proven: the M0000 grid identity for map $00 (closed: doors add no window there), then by
  induction a door: an FFA touch load out of a proven room whose cell centre lies within
  TOUCH_TOLERANCE of an AoM event box of the proven window that loads an AoM room. The FFA target
  room is that AoM room; its offset is the AoM landing minus the FFA landing, refined within one
  cell for round trips, then touch cells on door boxes, then the nearest boxes. The target is proven
  when a touch load of it back to the source room sits on a door box loading the source AoM room (a
  round trip), or every touch load of it sits on a door box. A grid neighbour of a known room
  continues into AoM (the same room further on, or the next AoM room at the same offset); that
  window is proven when every FFA touch load of the room sits on its door boxes, or when two proven
  neighbours continue to it.
- likely: a door match out of a likely room or without that confirmation, or a continued window no
  touch load contradicts whose walkability agrees with FFA open land on SHAPE_MIN of the 80 cells.
- none: no evidence.

Every candidate carries its shape score: cells where AoM walkability (tools/aom_cell_classes.py)
equals FFA open land (tools/ffa_room_cells.py), out of 80. Generic interiors get one window per
location that loads them.
"""

from __future__ import annotations

import argparse
import collections
import json
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools" / "extract"))

import aom_cell_classes as classes                                      # noqa: E402
import aom_room_links as links                                          # noqa: E402
import aom_world_cache as cache                                         # noqa: E402

PROBE = ROOT / "tools/aom_correspondence_probe.lua"
TABLE = ROOT / "docs/aom-correspondence.md"
ROOM_W, ROOM_H = cache.ROOM_CELLS_W, cache.ROOM_CELLS_H
TOUCH_TOLERANCE = 0.5
SHAPE_MIN = 0.6
PER_CELL = 8
RANK = {"proven": 2, "likely": 1}
NEIGHBOURS = ((1, 0), (-1, 0), (0, 1), (0, -1))


class CensusError(ValueError):
    """A reason no census was produced."""


class FfaLoad:
    __slots__ = ("map", "room", "kind", "cell", "target_map", "target_room", "landing")

    def __init__(self, fields: list[str]) -> None:
        self.map, self.room = int(fields[0], 16), (int(fields[1]), int(fields[2]))
        self.kind, self.cell = fields[3], (int(fields[4]), int(fields[5]))
        self.target_map, self.target_room = int(fields[6], 16), (int(fields[7]), int(fields[8]))
        self.landing = (float(fields[9]), float(fields[10]))


class FfaWorld:
    """FFA's used rooms and room loads, as the probe reports them."""

    def __init__(self, text: str) -> None:
        self.rooms: dict[int, set] = collections.defaultdict(set)
        self.loads: list[FfaLoad] = []
        for line in text.splitlines():
            fields = line.split()
            if fields and fields[0] == "room":
                self.rooms[int(fields[1], 16)].add((int(fields[2]), int(fields[3])))
            elif fields and fields[0] == "load":
                self.loads.append(FfaLoad(fields[1:]))
            elif fields and fields[0] == "error":
                raise CensusError(f"the shipping decoders refuse map ${fields[1]}: {' '.join(fields[2:])}")
        self.by_room: dict[tuple, list[FfaLoad]] = collections.defaultdict(list)
        for load in self.loads:
            self.by_room[(load.map, load.room)].append(load)

    def used(self, ffa_map: int, room: tuple[int, int]) -> bool:
        return room in self.rooms.get(ffa_map, ())

    def touches(self, ffa_map: int, room: tuple[int, int]) -> list[FfaLoad]:
        return [load for load in self.by_room.get((ffa_map, room), []) if load.kind == "touch"]


class AomRoom:
    __slots__ = ("map", "room", "cells", "collision", "boxes")

    def __init__(self, aom_map: int, record: dict) -> None:
        self.map, self.room, self.cells = aom_map, tuple(record["room"]), tuple(record["cells"])
        self.collision = record["collision"] == "placed"
        self.boxes = [(links.Box(*box[:5]), [links.Jump(j[0], (j[1], j[2]), j[3], j[4]) for j in box[5]])
                      for box in record["boxes"]]

    def door_boxes(self):
        return [(box, jumps) for box, jumps in self.boxes if jumps]


class AomWorld:
    def __init__(self, maps: dict[int, dict]) -> None:
        self.rooms = {(aom_map, tuple(record["room"])): AomRoom(aom_map, record)
                      for aom_map, data in maps.items() for record in data["rooms"]}

    @classmethod
    def from_cache_dir(cls, directory: pathlib.Path) -> AomWorld:
        maps = {}
        for path in sorted(directory.glob("M*.aomlinks.json")):
            data = json.loads(path.read_text(encoding="utf-8"))
            maps[data["map"]] = data
        if 0 not in maps:
            raise CensusError(f"no M0000.aomlinks.json in {directory}; run tools/aom_world_import.py")
        return cls(maps)

    def room(self, aom_map: int, room: tuple[int, int]) -> AomRoom | None:
        return self.rooms.get((aom_map, tuple(room)))


class Candidate:
    __slots__ = ("ffa_map", "room", "source", "confidence", "evidence", "shape")

    def __init__(self, ffa_map: int, room: tuple[int, int], source: cache.RoomSource, confidence: str,
                 evidence: str) -> None:
        self.ffa_map, self.room, self.source, self.confidence = ffa_map, room, source, confidence
        self.evidence: list[str] = [evidence]
        self.shape: int | None = None


def room_name(ffa_map: int, room: tuple[int, int]) -> str:
    return f"{ffa_map:02X}({room[0]:X},{room[1]:X})"


def door_box(aom_room: AomRoom, cell: tuple[int, int], offset: tuple[int, int]):
    """The nearest event box with room loads within TOUCH_TOLERANCE of the FFA cell's centre."""
    x, z = cell[0] + 0.5 + offset[0], cell[1] + 0.5 + offset[1]
    best = None
    for box, jumps in aom_room.door_boxes():
        distance = box.distance(x, z)
        if distance <= TOUCH_TOLERANCE and (best is None or distance < best[0]):
            best = (distance, box, jumps)
    return best


def door_agreement(ffa: FfaWorld, aom_room: AomRoom, ffa_map: int, room: tuple[int, int],
                   offset: tuple[int, int]) -> tuple[int, int, float]:
    """(touch loads on a door box, touch loads in the room, summed distance of the matched ones)."""
    touches = ffa.touches(ffa_map, room)
    matches = [door_box(aom_room, load.cell, offset) for load in touches]
    found = [match[0] for match in matches if match is not None]
    return len(found), len(touches), sum(found)


def round_trips(ffa: FfaWorld, aom_room: AomRoom, ffa_map: int, room: tuple[int, int], offset: tuple[int, int],
                back: tuple[int, tuple[int, int]], aom_back: tuple[int, tuple[int, int]]) -> int:
    """Touch loads of the room back to FFA room `back` that sit on a door box loading AoM `aom_back`."""
    count = 0
    for load in ffa.touches(ffa_map, room):
        if (load.target_map, load.target_room) != back:
            continue
        match = door_box(aom_room, load.cell, offset)
        count += match is not None and any((jump.map, jump.room) == aom_back for jump in match[2])
    return count


def refined_offset(ffa: FfaWorld, aom_room: AomRoom, ffa_map: int, room: tuple[int, int],
                   estimate: tuple[int, int], back, aom_back) -> tuple[int, int]:
    """The offset within one cell of the landing estimate with the most round trips, then the most
    touch cells on door boxes, nearest first."""
    options = [(estimate[0] + dx, estimate[1] + dz) for dz in (0, -1, 1) for dx in (0, -1, 1)]

    def rank(offset):
        found, _, distance = door_agreement(ffa, aom_room, ffa_map, room, offset)
        return (round_trips(ffa, aom_room, ffa_map, room, offset, back, aom_back), found, -distance,
                -abs(offset[0] - estimate[0]) - abs(offset[1] - estimate[1]))

    return max(options, key=rank)


class Census:
    """Every FFA room's candidate windows, built from the anchor outward."""

    def __init__(self, ffa: FfaWorld, aom: AomWorld, shape=None) -> None:
        self.ffa, self.aom, self.shape = ffa, aom, shape
        self.candidates: dict[tuple, dict[tuple, Candidate]] = collections.defaultdict(dict)
        self.anchor_hits = self.anchor_touches = 0

    def add(self, ffa_map: int, room: tuple[int, int], source: cache.RoomSource, confidence: str,
            evidence: str) -> bool:
        """Record a candidate; True when it is new or its confidence rose."""
        known = self.candidates[(ffa_map, room)].get(source.key())
        if known is None:
            self.candidates[(ffa_map, room)][source.key()] = Candidate(ffa_map, room, source, confidence, evidence)
            return True
        if evidence not in known.evidence:
            known.evidence.append(evidence)
        if RANK[confidence] > RANK[known.confidence]:
            known.confidence = confidence
            return True
        return False

    def run(self) -> Census:
        queue = collections.deque()
        for room in sorted(self.ffa.rooms.get(0, ()), key=lambda r: (r[1], r[0])):
            aom_room = self.aom.room(0, room)
            if aom_room is None:
                continue
            for load in self.ffa.touches(0, room):
                self.anchor_touches += 1
                self.anchor_hits += door_box(aom_room, load.cell, (0, 0)) is not None
            self.add(0, room, cache.RoomSource(0, room), "proven", "M0000 grid identity")
            queue.append((0, room))
        while queue:
            while queue:
                ffa_map, room = queue.popleft()
                for candidate in list(self.candidates[(ffa_map, room)].values()):
                    queue.extend(self.doors(candidate))
            queue.extend(self.continue_rooms())
        return self

    def doors(self, candidate: Candidate) -> list[tuple]:
        aom_room = self.aom.room(candidate.source.aom_map, candidate.source.room)
        reached = []
        for load in self.ffa.touches(candidate.ffa_map, candidate.room):
            match = door_box(aom_room, load.cell, candidate.source.offset)
            # Map $00 is the anchor: its windows are the grid identity, not what a door implies.
            if match is None or load.target_map == 0 or not self.ffa.used(load.target_map, load.target_room):
                continue
            _, box, jumps = match
            back = (candidate.ffa_map, candidate.room)
            aom_back = (candidate.source.aom_map, candidate.source.room)
            for jump in jumps:
                target = self.aom.room(jump.map, jump.room)
                if target is None:
                    continue
                estimate = (round(jump.x - load.landing[0]), round(jump.z - load.landing[1]))
                offset = refined_offset(self.ffa, target, load.target_map, load.target_room, estimate, back, aom_back)
                if self.same_room_known(load.target_map, load.target_room, jump, offset):
                    continue
                found, touches, _ = door_agreement(self.ffa, target, load.target_map, load.target_room, offset)
                trips = round_trips(self.ffa, target, load.target_map, load.target_room, offset, back, aom_back)
                confirmed = trips > 0 or found == touches
                confidence = candidate.confidence if confirmed else "likely"
                source = cache.RoomSource(jump.map, jump.room, offset)
                evidence = (f"{room_name(load.map, load.room)} touch c({load.cell[0]},{load.cell[1]}) on "
                            f"M{candidate.source.aom_map:04d}({candidate.source.room[0]},{candidate.source.room[1]}) "
                            f"{box.name}" + (", round trip" if trips else "")
                            + ("" if confirmed else f", {found} of {touches} touch loads on door boxes"))
                if self.add(load.target_map, load.target_room, source, confidence, evidence):
                    reached.append((load.target_map, load.target_room))
        return reached

    def same_room_known(self, ffa_map: int, room: tuple[int, int], jump, offset: tuple[int, int]) -> bool:
        """The FFA room already has a window on this AoM room at another offset."""
        return any(c.source.aom_map == jump.map and c.source.room == jump.room and c.source.offset != offset
                   for c in self.candidates.get((ffa_map, room), {}).values())

    def continuation(self, source: cache.RoomSource, step: tuple[int, int]) -> cache.RoomSource | None:
        """The AoM window one FFA room further along `step`."""
        aom_room = self.aom.room(source.aom_map, source.room)
        offset = (source.offset[0] + step[0] * ROOM_W, source.offset[1] + step[1] * ROOM_H)
        if 0 <= offset[0] and offset[0] + ROOM_W <= aom_room.cells[0] + 1 \
                and 0 <= offset[1] and offset[1] + ROOM_H <= aom_room.cells[1] + 1:
            return cache.RoomSource(source.aom_map, source.room, offset)
        neighbour = (source.room[0] + step[0], source.room[1] + step[1])
        if self.aom.room(source.aom_map, neighbour) is None:
            return None
        return cache.RoomSource(source.aom_map, neighbour, source.offset)

    def continue_rooms(self) -> list[tuple]:
        """Continue known rooms into their grid neighbours through AoM. A continued window is proven
        when every FFA touch load of the room sits on one of its door boxes, or when two proven
        neighbours continue to it; likely when no touch load contradicts it and the shapes agree on
        SHAPE_MIN of the cells."""
        offers: dict[tuple, dict[tuple, list]] = collections.defaultdict(lambda: collections.defaultdict(list))
        for (ffa_map, room), windows in sorted(self.candidates.items()):
            for candidate in sorted(windows.values(), key=lambda c: c.source.key()):
                for step in NEIGHBOURS:
                    other = (room[0] + step[0], room[1] + step[1])
                    known = self.candidates.get((ffa_map, other), {})
                    if not self.ffa.used(ffa_map, other) or any(c.confidence == "proven" for c in known.values()):
                        continue
                    source = self.continuation(candidate.source, step)
                    if source is not None and self.aom.room(source.aom_map, source.room).collision:
                        offers[(ffa_map, other)][source.key()].append((candidate, source))
        added = []
        for (ffa_map, room), by_source in sorted(offers.items()):
            for _, offered in sorted(by_source.items()):
                source = offered[0][1]
                if self.same_room_known(ffa_map, room, links.Jump(source.aom_map, source.room, 0, 0), source.offset):
                    continue
                found, touches, _ = door_agreement(self.ffa, self.aom.room(source.aom_map, source.room),
                                                   ffa_map, room, source.offset)
                proven_from = sorted({room_name(ffa_map, c.room) for c, _ in offered if c.confidence == "proven"})
                evidence = "continues " + " ".join(sorted({room_name(ffa_map, c.room) for c, _ in offered}))
                if touches and found == touches:
                    confidence = "proven"
                    evidence += f", {found} of {touches} touch loads on door boxes"
                elif len(proven_from) >= 2:
                    confidence = "proven"
                elif found == touches and not self.candidates.get((ffa_map, room)) and self.shape is not None \
                        and self.shape(ffa_map, room, source) >= SHAPE_MIN * ROOM_W * ROOM_H:
                    confidence = "likely"
                else:
                    continue
                if self.add(ffa_map, room, source, confidence, evidence):
                    added.append((ffa_map, room))
        return added

    def score(self) -> None:
        for windows in self.candidates.values():
            for candidate in windows.values():
                aom_room = self.aom.room(candidate.source.aom_map, candidate.source.room)
                if self.shape is not None and aom_room.collision:
                    candidate.shape = self.shape(candidate.ffa_map, candidate.room, candidate.source)

    def best(self, ffa_map: int, room: tuple[int, int]) -> list[Candidate]:
        windows = self.candidates.get((ffa_map, room), {})
        return sorted(windows.values(), key=lambda c: (-RANK[c.confidence], -(c.shape or 0), c.source.key()))


class ShapeScorer:
    """Cells of an FFA room where AoM walkability in the window equals FFA open land."""

    def __init__(self, rom_bytes: bytes) -> None:
        from ffa_rom import Rom
        from ffa_room_cells import FfaMapCells
        self.rom, self.cells_type = Rom(rom_bytes), FfaMapCells
        self.ffa_cells: dict[int, object] = {}
        self.caches: dict[int, dict] = {}
        self.memo: dict[tuple, int] = {}

    def __call__(self, ffa_map: int, room: tuple[int, int], source: cache.RoomSource) -> int:
        key = (ffa_map, room, source.key())
        if key not in self.memo:
            self.memo[key] = self.measure(ffa_map, room, source)
        return self.memo[key]

    def measure(self, ffa_map: int, room: tuple[int, int], source: cache.RoomSource) -> int:
        if source.aom_map not in self.caches:
            path = cache.CACHE_DIR / f"M{source.aom_map:04d}.aomworld"
            self.caches[source.aom_map] = {(r.x, r.y): r for r in cache.read_cache(path)[4]}
        if ffa_map not in self.ffa_cells:
            self.ffa_cells[ffa_map] = self.cells_type(self.rom, ffa_map)
        placed = cache.placed(self.caches[source.aom_map][source.room], room, source)
        grid = (room[0] + 1, room[1] + 1)
        world = classes.AomWorld(cache.top_floors([placed], grid, PER_CELL),
                                 [t for _, t in cache.steep_triangles([placed], classes.WALL_MASK)],
                                 [t for _, t in cache.steep_triangles([placed], classes.CLIMB_RAIL_MASK)], PER_CELL)
        agree = 0
        for z in range(room[1] * ROOM_H, (room[1] + 1) * ROOM_H):
            for x in range(room[0] * ROOM_W, (room[0] + 1) * ROOM_W):
                agree += world.cell((x, z)).walkable == self.ffa_cells[ffa_map].open_land(x, z)
        return agree


def run_probe(rom_path: pathlib.Path) -> str:
    luajit = shutil.which("luajit")
    if luajit is None:
        raise CensusError("luajit is not installed (Fedora: sudo dnf install luajit; Debian/Ubuntu: "
                          "sudo apt install luajit; macOS: brew install luajit)")
    result = subprocess.run([luajit, str(PROBE)], cwd=ROOT, check=False, text=True, capture_output=True,
                            input=f"{rom_path}\n")
    if result.returncode != 0:
        raise CensusError(f"the shipping decoders refused the ROM: {result.stderr.strip()}")
    return result.stdout


def document(census: Census) -> str:
    ffa = census.ffa
    lines = ["# AoM correspondence census", "",
             "Generated by `uv run --frozen python tools/aom_correspondence.py write` from the player's FFA ROM "
             "and the private AoM import (tools/aom_world_import.py); do not edit by hand. A window is "
             "`M#### (x,y)` plus `+(dx,dz)`, the AoM room-local cell FFA cell (0,0) lies on. `shape` counts "
             "the 80 cells where AoM walkability equals FFA open land. Method and confidence rules: the "
             "tool's docstring.", "",
             f"Anchor: {census.anchor_hits} of {census.anchor_touches} map-$00 touch loads sit on an M0000 "
             f"door box of their own room cell.", "",
             "| FFA map | rooms | proven | likely | none |", "|---|---|---|---|---|"]
    totals = collections.Counter()
    per_map = {}
    for ffa_map in sorted(ffa.rooms):
        counts = collections.Counter()
        for room in ffa.rooms[ffa_map]:
            best = census.best(ffa_map, room)
            counts[best[0].confidence if best else "none"] += 1
        per_map[ffa_map] = counts
        totals.update(counts)
        lines.append(f"| ${ffa_map:02X} | {len(ffa.rooms[ffa_map])} | {counts['proven']} | {counts['likely']} | "
                     f"{counts['none']} |")
    lines.append(f"| all | {sum(len(r) for r in ffa.rooms.values())} | {totals['proven']} | {totals['likely']} | "
                 f"{totals['none']} |")
    for ffa_map in sorted(ffa.rooms):
        lines += ["", f"## Map ${ffa_map:02X}", ""]
        rooms = sorted(ffa.rooms[ffa_map], key=lambda r: (r[1], r[0]))
        found = [room for room in rooms if census.best(ffa_map, room)]
        if ffa_map == 0:
            lines.append(f"All {len(rooms)} used rooms: M0000 identity, proven by the anchor.")
        elif found:
            lines += ["| FFA room | AoM window | confidence | shape | evidence |", "|---|---|---|---|---|"]
            for room in found:
                for candidate in census.best(ffa_map, room):
                    lines.append(f"| ({room[0]},{room[1]}) | {candidate.source.label()} | {candidate.confidence} | "
                                 f"{'-' if candidate.shape is None else candidate.shape} | "
                                 f"{'; '.join(sorted(candidate.evidence))} |")
        none = [room for room in rooms if not census.best(ffa_map, room)]
        if none and ffa_map != 0:
            lines += ["", "No evidence: " + " ".join(f"({x},{y})" for x, y in none)]
    return "\n".join(lines) + "\n"


def registration_gaps(census: Census) -> list[str]:
    """Registered windows the census does not prove."""
    gaps = []
    for ffa_map, registration in sorted(cache.REGISTRATIONS.items()):
        for room, source in sorted(registration.rooms.items()):
            known = census.candidates.get((ffa_map, room), {}).get(source.key())
            if known is None or known.confidence != "proven":
                gaps.append(f"{room_name(ffa_map, room)} -> {source.label()} is "
                            f"{'not a candidate' if known is None else known.confidence}")
    return gaps


def build(args) -> Census:
    import check_plateau_heights as plateaus
    rom_path = plateaus.resolve_ffa_rom(args.rom)
    if rom_path is None or not rom_path.is_file():
        raise CensusError("no FFA ROM (checked --rom, $FFA_ROM, third_party/FFA-Disassembly/rom.gb)")
    census = Census(FfaWorld(run_probe(rom_path)), AomWorld.from_cache_dir(cache.CACHE_DIR),
                    ShapeScorer(rom_path.read_bytes()))
    census.run().score()
    return census


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--rom", help="FFA ROM (else $FFA_ROM, else the FFA-Disassembly rom.gb)")
    parser.add_argument("command", nargs="?", choices=("write", "check"))
    args = parser.parse_args()
    if args.selftest:
        import aom_correspondence_selftest
        return aom_correspondence_selftest.run()
    if args.command is None:
        parser.error("choose write or check")
    try:
        census = build(args)
    except (OSError, CensusError, cache.CacheError, json.JSONDecodeError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    text = document(census)
    gaps = registration_gaps(census)
    if args.command == "write":
        TABLE.write_text(text, encoding="utf-8")
        print(f"wrote {TABLE.relative_to(ROOT)}")
    elif TABLE.read_text(encoding="utf-8") != text:
        print(f"error: {TABLE.relative_to(ROOT)} is stale; run write", file=sys.stderr)
        return 1
    for gap in gaps:
        print(f"registration not proven: {gap}", file=sys.stderr)
    print("\n".join(line for line in text.splitlines() if line.startswith(("| $", "| all"))))
    return 1 if gaps else 0


if __name__ == "__main__":
    raise SystemExit(main())
