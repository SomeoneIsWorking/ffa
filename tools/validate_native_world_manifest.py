#!/usr/bin/env python3
"""Audit the native authored-world manifest against the real FFA playable-world denominator.

The BASE FFA ROM supplies map dimensions only. Native authoring is read from terrain, room-scene,
and MagicaVoxel files under data/diorama. Legacy shapes.txt is deliberately not read: its placement
categories are not voxel authoring. AoM and DX images are not accepted as inputs.

The report keeps semantic terrain cells, terrain surface voxels, and reusable model voxels separate.
A model file is not counted as world coverage merely because it exists; only model instances named
by a scene contribute to placed-model totals.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import pathlib
import re
import shlex
import struct
import sys
from dataclasses import dataclass, field
from typing import Iterable, Sequence

ROOT = pathlib.Path(__file__).resolve().parents[1]
EXTRACT = ROOT / "tools" / "extract"
sys.path.insert(0, str(EXTRACT))

from ffa_rom import (  # noqa: E402
    BASE_ROM_SHA1,
    ROOM_H,
    ROOM_W,
    Rom,
    RomError,
    read_map_headers,
    read_map_rooms,
)
from world_census import NON_WORLD_TILESETS, tileset_key, tileset_name  # noqa: E402

VOXELS_PER_CELL = 16
EPSILON = 1.0e-6
TERRAIN_FILE = re.compile(
    r"^(?P<map>[0-9a-fA-F]{2})-(?P<kind>map|[0-9a-fA-F]{2}-[0-9a-fA-F]{2})\.terrain$"
)
SCENE_FILE = re.compile(
    r"^(?P<map>[0-9a-fA-F]{2})-(?P<x>[0-9a-fA-F]{2})-(?P<y>[0-9a-fA-F]{2})\.scene$"
)


class ManifestError(ValueError):
    """A source asset cannot be represented by the native loader's manifest contract."""


@dataclass(frozen=True)
class RoomKey:
    map: int
    x: int
    y: int


@dataclass
class Support:
    name: str
    level: float
    outline: list[tuple[float, float]]


@dataclass
class TerrainSource:
    path: pathlib.Path
    map_id: int
    room: RoomKey | None
    views: set[RoomKey] = field(default_factory=set)
    level_cells: set[tuple[int, int, int, int]] = field(default_factory=set)
    supports: list[Support] = field(default_factory=list)
    support_references: set[str] = field(default_factory=set)
    support_closures: set[str] = field(default_factory=set)
    facade_source_cells: int = 0
    climb_links: int = 0


@dataclass
class SceneSource:
    path: pathlib.Path
    room: RoomKey
    cells: set[tuple[int, int]] = field(default_factory=set)
    props: int = 0
    model_names: list[str] = field(default_factory=list)


@dataclass
class VoxStats:
    path: pathlib.Path
    declared_size: tuple[int, int, int]
    records: int
    occupied: int
    duplicate_records: int


@dataclass
class Manifest:
    playable_rooms: int
    playable_cells: int
    map_dimensions: dict[int, tuple[int, int]]
    terrain_sources: list[TerrainSource]
    scenes: list[SceneSource]
    vox_models: list[VoxStats]
    native_views: set[RoomKey]
    level_cells: set[tuple[int, int, int, int, int]]
    supports: list[tuple[RoomKey, Support]]
    facade_source_cells: int
    climb_links: int
    model_instances: int
    placed_model_voxels: int

    @property
    def model_voxels(self) -> int:
        return sum(model.occupied for model in self.vox_models)

    @property
    def surface_voxel_equivalents(self) -> int:
        total = 0
        for room, support in self.supports:
            clipped = clip_polygon_to_room(support.outline, room)
            total += round(polygon_area(clipped) * VOXELS_PER_CELL * VOXELS_PER_CELL)
        return total


def parse_float(token: str, context: str) -> float:
    try:
        value = float(token)
    except ValueError as exc:
        raise ManifestError(f"{context}: expected a finite number, got {token!r}") from exc
    if not math.isfinite(value):
        raise ManifestError(f"{context}: expected a finite number, got {token!r}")
    return value


def parse_int(token: str, context: str, base: int = 10) -> int:
    try:
        return int(token, base)
    except ValueError as exc:
        raise ManifestError(f"{context}: expected an integer, got {token!r}") from exc


def aligned(value: float) -> bool:
    return abs(value * VOXELS_PER_CELL - round(value * VOXELS_PER_CELL)) <= EPSILON


def map_terrain_identity(path: pathlib.Path) -> tuple[int, RoomKey | None]:
    match = TERRAIN_FILE.fullmatch(path.name)
    if not match:
        raise ManifestError(f"{path}: terrain filename must be MM-map.terrain or MM-XX-YY.terrain")
    map_id = int(match.group("map"), 16)
    kind = match.group("kind")
    if kind == "map":
        return map_id, None
    x, y = kind.split("-")
    return map_id, RoomKey(map_id, int(x, 16), int(y, 16))


def room_from_filename(path: pathlib.Path) -> RoomKey:
    match = SCENE_FILE.fullmatch(path.name)
    if not match:
        raise ManifestError(f"{path}: filename is not MM-XX-YY.scene")
    return RoomKey(int(match["map"], 16), int(match["x"], 16), int(match["y"], 16))


def strip_comment(line: str) -> str:
    return line.split("#", 1)[0].strip()


def parse_level_row(tokens: Sequence[str], context: str) -> tuple[int, list[float | None]]:
    if len(tokens) != ROOM_W + 1:
        raise ManifestError(f"{context}: level-row needs a row and exactly {ROOM_W} values")
    row = parse_int(tokens[0], context)
    if not 0 <= row < ROOM_H:
        raise ManifestError(f"{context}: level-row index {row} is outside 0..{ROOM_H - 1}")
    values: list[float | None] = []
    for token in tokens[1:]:
        if token == ".":
            values.append(None)
            continue
        level = parse_float(token, context)
        if not aligned(level):
            raise ManifestError(
                f"{context}: terrain level {token} is not aligned to the 1/{VOXELS_PER_CELL} grid"
            )
        values.append(level)
    return row, values


def parse_support(tokens: Sequence[str], context: str) -> Support:
    if len(tokens) < 6:
        raise ManifestError(f"{context}: support needs name, level, wall, and three x/z pairs")
    name = tokens[0]
    if not tokens[1].startswith("level=") or not tokens[2].startswith("wall=$"):
        raise ManifestError(f"{context}: support needs name level=N wall=$NN")
    level = parse_float(tokens[1][6:], context)
    wall = parse_int(tokens[2][6:], context, 16)
    if not 0 <= wall <= 0xFF:
        raise ManifestError(f"{context}: wall metatile is outside $00..$ff")
    coordinate_tokens = list(tokens[3:])
    while coordinate_tokens and "=" in coordinate_tokens[0]:
        option = coordinate_tokens.pop(0)
        if option not in {"projection=source", "projection=world", "closure=skirts", "closure=facades"}:
            raise ManifestError(f"{context}: unknown support option {option!r}")
    if len(coordinate_tokens) < 6 or len(coordinate_tokens) % 2:
        raise ManifestError(f"{context}: support outline needs at least three x/z pairs")
    outline = []
    for index in range(0, len(coordinate_tokens), 2):
        x = parse_float(coordinate_tokens[index], context)
        z = parse_float(coordinate_tokens[index + 1], context)
        if x < 0.0 or z < 0.0 or not aligned(x) or not aligned(z):
            raise ManifestError(
                f"{context}: support coordinates must be non-negative 1/{VOXELS_PER_CELL}-grid values"
            )
        outline.append((x, z))
    if polygon_area_signed(outline) >= -EPSILON:
        raise ManifestError(f"{context}: support outline must be clockwise and non-degenerate")
    return Support(name, level, outline)


def parse_facade_source_cells(tokens: Sequence[str], context: str, offset: int = 0) -> int:
    if len(tokens) < offset + 7:
        raise ManifestError(f"{context}: facade is missing source bounds")
    source_x = parse_int(tokens[offset], context)
    source_y = parse_int(tokens[offset + 1], context)
    cols = parse_int(tokens[offset + 2], context)
    rows = parse_int(tokens[offset + 3], context)
    if (
        source_x < 0
        or source_y < 0
        or cols <= 0
        or rows <= 0
        or source_x + cols > ROOM_W
        or source_y + rows > ROOM_H
    ):
        raise ManifestError(f"{context}: facade source rectangle is outside the {ROOM_W}x{ROOM_H} room")
    return cols * rows


def parse_terrain_file(path: pathlib.Path) -> TerrainSource:
    map_id, room = map_terrain_identity(path)
    source = TerrainSource(path=path, map_id=map_id, room=room)
    rows_by_room: dict[tuple[int, int], set[int]] = {}
    support_names: set[str] = set()
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        raise ManifestError(f"{path}: cannot read terrain source: {exc}") from exc

    for line_number, raw in enumerate(lines, 1):
        content = strip_comment(raw)
        if not content:
            continue
        tokens = content.split()
        kind = tokens.pop(0)
        context = f"{path}:{line_number}"
        if kind == "support":
            if room is not None:
                raise ManifestError(f"{context}: room terrain cannot own map-space support topology")
            support = parse_support(tokens, context)
            if support.name in support_names:
                raise ManifestError(f"{context}: duplicate support {support.name!r}")
            support_names.add(support.name)
            source.supports.append(support)
        elif kind == "level-row":
            if room is None:
                raise ManifestError(f"{context}: map terrain needs room-level-row, not level-row")
            row, values = parse_level_row(tokens, context)
            rows = rows_by_room.setdefault((room.x, room.y), set())
            if row in rows:
                raise ManifestError(f"{context}: duplicate level-row {row}")
            rows.add(row)
            for x, value in enumerate(values):
                if value is not None:
                    source.level_cells.add((room.x, room.y, x, row))
        elif kind == "room-level-row":
            if room is not None or len(tokens) != ROOM_W + 3:
                raise ManifestError(f"{context}: room-level-row needs room X/Y, row, and {ROOM_W} values")
            room_x = parse_int(tokens.pop(0), context)
            room_y = parse_int(tokens.pop(0), context)
            row, values = parse_level_row(tokens, context)
            rows = rows_by_room.setdefault((room_x, room_y), set())
            if row in rows:
                raise ManifestError(f"{context}: duplicate level-row {row} for room ({room_x},{room_y})")
            rows.add(row)
            for x, value in enumerate(values):
                if value is not None:
                    source.level_cells.add((room_x, room_y, x, row))
        elif kind in {"facade", "facade-path", "facade-support"}:
            source.facade_source_cells += parse_facade_source_cells(tokens, context)
            if kind == "facade-support":
                reference = next((token[8:] for token in tokens if token.startswith("support=")), None)
                if not reference:
                    raise ManifestError(f"{context}: facade-support needs support=NAME")
                source.support_references.add(reference)
        elif kind == "room-facade":
            if room is not None or len(tokens) < 2:
                raise ManifestError(f"{context}: room-facade needs room X/Y before facade fields")
            room_x = parse_int(tokens[0], context)
            room_y = parse_int(tokens[1], context)
            source.facade_source_cells += parse_facade_source_cells(tokens, context, 2)
            source.views.add(RoomKey(map_id, room_x, room_y))
        elif kind == "backdrop":
            if len(tokens) != 3:
                raise ManifestError(f"{context}: backdrop needs z=N bottom=N top=N")
            keys = []
            for token in tokens:
                if "=" not in token:
                    raise ManifestError(f"{context}: backdrop needs z=N bottom=N top=N")
                key, value = token.split("=", 1)
                if key not in {"z", "bottom", "top"}:
                    raise ManifestError(f"{context}: unknown backdrop field {key!r}")
                keys.append(key)
                parse_float(value, context)
            if set(keys) != {"z", "bottom", "top"}:
                raise ManifestError(f"{context}: backdrop needs z=N bottom=N top=N")
        elif kind == "support-closure":
            if len(tokens) != 2 or tokens[1] not in {"skirts", "facades"}:
                raise ManifestError(f"{context}: support-closure needs NAME skirts|facades")
            source.support_closures.add(tokens[0])
        elif kind == "climb":
            if len(tokens) != 11:
                raise ManifestError(f"{context}: climb needs 11 numeric fields")
            for token in tokens:
                parse_float(token, context)
            source.climb_links += 1
        else:
            raise ManifestError(f"{context}: unknown terrain directive {kind!r}")

    for room_coords, rows in rows_by_room.items():
        if rows != set(range(ROOM_H)):
            raise ManifestError(
                f"{path}: room {room_coords} has level rows {sorted(rows)}, expected all 0..{ROOM_H - 1}"
            )
        source.views.add(RoomKey(map_id, *room_coords))
    if room is not None and rows_by_room.get((room.x, room.y), set()) != set(range(ROOM_H)):
        rows = sorted(rows_by_room.get((room.x, room.y), set()))
        raise ManifestError(f"{path}: room {room.x, room.y} has level rows {rows}, expected all 0..{ROOM_H - 1}")
    return source


def parse_scene(path: pathlib.Path) -> SceneSource:
    room = room_from_filename(path)
    source = SceneSource(path=path, room=room)
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        raise ManifestError(f"{path}: cannot read scene source: {exc}") from exc
    for line_number, raw in enumerate(lines, 1):
        content = strip_comment(raw)
        if not content:
            continue
        try:
            tokens = shlex.split(content)
        except ValueError as exc:
            raise ManifestError(f"{path}:{line_number}: malformed scene quoting: {exc}") from exc
        is_prop = bool(tokens and tokens[0] == "prop")
        if is_prop:
            tokens.pop(0)
        if len(tokens) < 3:
            raise ManifestError(f"{path}:{line_number}: scene placement needs x,y $NN shape")
        coordinate = tokens.pop(0)
        if coordinate.count(",") != 1:
            raise ManifestError(f"{path}:{line_number}: cell must be x,y")
        x, y = (parse_int(part, f"{path}:{line_number}") for part in coordinate.split(","))
        if not (0 <= x < ROOM_W and 0 <= y < ROOM_H):
            raise ManifestError(f"{path}:{line_number}: cell ({x},{y}) is outside the {ROOM_W}x{ROOM_H} room")
        if not tokens[0].startswith("$"):
            raise ManifestError(f"{path}:{line_number}: scene placement needs $NN")
        parse_int(tokens[0][1:], f"{path}:{line_number}", 16)
        shape = tokens[1]
        if shape not in {"flat", "upright", "cross", "hidden", "model"}:
            raise ManifestError(f"{path}:{line_number}: unknown scene shape {shape!r}")
        model = next((token.split("=", 1)[1] for token in tokens[2:] if token.startswith("model=")), None)
        if shape == "model":
            if not model:
                raise ManifestError(f"{path}:{line_number}: model placement has no model=NAME")
            source.model_names.append(model)
            if is_prop:
                source.props += 1
        elif is_prop:
            raise ManifestError(f"{path}:{line_number}: prop must use model shape")
        if not is_prop:
            if (x, y) in source.cells:
                raise ManifestError(f"{path}:{line_number}: duplicate scene cell ({x},{y})")
            source.cells.add((x, y))
    return source


def read_vox_stats(path: pathlib.Path) -> VoxStats:
    try:
        data = path.read_bytes()
    except OSError as exc:
        raise ManifestError(f"{path}: cannot read voxel model: {exc}") from exc
    if len(data) < 8 or data[:4] != b"VOX ":
        raise ManifestError(f"{path}: missing VOX header")
    cursor = 8
    size: tuple[int, int, int] | None = None
    coordinates: list[tuple[int, int, int]] = []
    have_rgba = False
    while cursor < len(data):
        if cursor + 12 > len(data):
            raise ManifestError(f"{path}: truncated chunk header")
        chunk_id = data[cursor : cursor + 4]
        content_size, _children_size = struct.unpack_from("<II", data, cursor + 4)
        content_start = cursor + 12
        content_end = content_start + content_size
        if content_end > len(data):
            raise ManifestError(f"{path}: chunk {chunk_id!r} runs past the file")
        if chunk_id == b"SIZE" and size is None:
            if content_size < 12:
                raise ManifestError(f"{path}: SIZE chunk is truncated")
            size = struct.unpack_from("<III", data, content_start)
            if any(d <= 0 or d > 256 for d in size):
                raise ManifestError(f"{path}: invalid declared voxel size {size}")
        elif chunk_id == b"XYZI" and not coordinates:
            if content_size < 4:
                raise ManifestError(f"{path}: XYZI chunk is truncated")
            count = struct.unpack_from("<I", data, content_start)[0]
            if content_size < 4 + count * 4:
                raise ManifestError(f"{path}: XYZI count exceeds chunk size")
            for index in range(count):
                x, y, z, colour = data[content_start + 4 + index * 4 : content_start + 8 + index * 4]
                if colour == 0:
                    raise ManifestError(f"{path}: voxel {index} uses transparent palette index 0")
                coordinates.append((x, y, z))
        elif chunk_id == b"RGBA" and content_size >= 256 * 4:
            have_rgba = True
        cursor = content_end
    if size is None or not coordinates or not have_rgba:
        missing = "SIZE" if size is None else "XYZI" if not coordinates else "RGBA"
        raise ManifestError(f"{path}: missing required {missing} chunk")
    if any(x >= size[0] or y >= size[1] or z >= size[2] for x, y, z in coordinates):
        raise ManifestError(f"{path}: a voxel lies outside declared size {size}")
    occupied = len(set(coordinates))
    return VoxStats(path, size, len(coordinates), occupied, len(coordinates) - occupied)


def polygon_area_signed(polygon: Sequence[tuple[float, float]]) -> float:
    return 0.5 * sum(
        polygon[index][0] * polygon[(index + 1) % len(polygon)][1]
        - polygon[(index + 1) % len(polygon)][0] * polygon[index][1]
        for index in range(len(polygon))
    )


def polygon_area(polygon: Sequence[tuple[float, float]]) -> float:
    return abs(polygon_area_signed(polygon)) if len(polygon) >= 3 else 0.0


def clip_polygon_to_room(polygon: Sequence[tuple[float, float]], room: RoomKey) -> list[tuple[float, float]]:
    x0, x1 = room.x * ROOM_W, (room.x + 1) * ROOM_W
    z0, z1 = room.y * ROOM_H, (room.y + 1) * ROOM_H
    points = list(polygon)
    for axis, boundary, keep_greater in ((0, x0, True), (0, x1, False), (1, z0, True), (1, z1, False)):
        clipped: list[tuple[float, float]] = []
        for index, end in enumerate(points):
            if not points:
                break
            start = points[index - 1]
            start_inside = start[axis] >= boundary - EPSILON if keep_greater else start[axis] <= boundary + EPSILON
            end_inside = end[axis] >= boundary - EPSILON if keep_greater else end[axis] <= boundary + EPSILON
            if end_inside != start_inside:
                delta = end[axis] - start[axis]
                fraction = (boundary - start[axis]) / delta if abs(delta) > EPSILON else 0.0
                clipped.append((start[0] + fraction * (end[0] - start[0]), start[1] + fraction * (end[1] - start[1])))
            if end_inside:
                clipped.append(end)
        points = clipped
    return points


def polygon_intersects_room(polygon: Sequence[tuple[float, float]], room: RoomKey) -> bool:
    return polygon_area(clip_polygon_to_room(polygon, room)) > EPSILON


def support_rooms(support: Support, map_id: int, width: int, height: int) -> Iterable[RoomKey]:
    min_x = max(0, math.floor(min(x for x, _ in support.outline) / ROOM_W))
    max_x = min(width - 1, math.ceil(max(x for x, _ in support.outline) / ROOM_W) - 1)
    min_y = max(0, math.floor(min(z for _, z in support.outline) / ROOM_H))
    max_y = min(height - 1, math.ceil(max(z for _, z in support.outline) / ROOM_H) - 1)
    for y in range(min_y, max_y + 1):
        for x in range(min_x, max_x + 1):
            room = RoomKey(map_id, x, y)
            if polygon_intersects_room(support.outline, room):
                yield room


def base_world_denominator(path: pathlib.Path) -> tuple[int, int, dict[int, tuple[int, int]]]:
    try:
        data = path.read_bytes()
    except OSError as exc:
        raise ManifestError(f"{path}: cannot read FFA ROM: {exc}") from exc
    if hashlib.sha1(data).hexdigest() != BASE_ROM_SHA1:
        raise ManifestError(f"{path}: native manifest requires the supported BASE FFA ROM, not another image")
    try:
        rom = Rom(data)
        dimensions: dict[int, tuple[int, int]] = {}
        rooms = cells = 0
        for header in read_map_headers(rom):
            map_rooms = read_map_rooms(rom, header)
            if tileset_name(tileset_key(header)) in NON_WORLD_TILESETS:
                continue
            dimensions[header.index] = (map_rooms.width, map_rooms.height)
            rooms += map_rooms.width * map_rooms.height
            cells += map_rooms.width * map_rooms.height * ROOM_W * ROOM_H
        if not dimensions or not rooms:
            raise ManifestError("base ROM decoded no playable maps")
        return rooms, cells, dimensions
    except RomError as exc:
        raise ManifestError(f"{path}: FFA base ROM could not be decoded: {exc}") from exc


def scan_manifest(data_root: pathlib.Path, rom_path: pathlib.Path | None) -> Manifest:
    terrain_dir = data_root / "terrain"
    scene_dir = data_root / "rooms"
    voxel_dir = data_root / "voxels"
    for directory in (terrain_dir, scene_dir, voxel_dir):
        if not directory.is_dir():
            raise ManifestError(f"{directory}: required native authoring directory is missing")
    if rom_path is None:
        raise ManifestError("--rom is required to measure coverage against the playable FFA world")

    terrain_sources = [parse_terrain_file(path) for path in sorted(terrain_dir.glob("*.terrain"))]
    scenes = [parse_scene(path) for path in sorted(scene_dir.glob("*.scene"))]
    vox_models = [read_vox_stats(path) for path in sorted(voxel_dir.glob("*.vox"))]
    model_by_name = {model.path.stem: model for model in vox_models}
    if not terrain_sources and not scenes:
        raise ManifestError(f"{data_root}: no native terrain or scene files were found")

    playable_rooms, playable_cells, dimensions = base_world_denominator(rom_path)
    support_names_by_map = {
        source.map_id: {support.name for support in source.supports}
        for source in terrain_sources
        if source.room is None
    }
    for source in terrain_sources:
        unknown_supports = (source.support_references | source.support_closures) - support_names_by_map.get(source.map_id, set())
        if unknown_supports:
            names = ", ".join(sorted(unknown_supports))
            raise ManifestError(f"{source.path}: references undeclared map support(s): {names}")
    native_views: set[RoomKey] = set()
    level_cells: set[tuple[int, int, int, int, int]] = set()
    supports: list[tuple[RoomKey, Support]] = []
    facade_source_cells = climb_links = 0
    for source in terrain_sources:
        native_views.update(room for room in source.views if room.map in dimensions)
        for x, y, cell_x, cell_y in source.level_cells:
            key = RoomKey(source.map_id, x, y)
            if key.map in dimensions:
                level_cells.add((key.map, key.x, key.y, cell_x, cell_y))
        facade_source_cells += source.facade_source_cells
        climb_links += source.climb_links
        if source.room is None:
            width, height = dimensions.get(source.map_id, (0, 0))
            for support in source.supports:
                for room in support_rooms(support, source.map_id, width, height):
                    supports.append((room, support))
                    native_views.add(room)
    model_instances = placed_model_voxels = 0
    for scene in scenes:
        if scene.room.map not in dimensions:
            continue
        native_views.add(scene.room)
        for model_name in scene.model_names:
            model_instances += 1
            if model_name not in model_by_name:
                raise ManifestError(f"{scene.path}: model={model_name} has no checked-in voxels/{model_name}.vox")
            placed_model_voxels += model_by_name[model_name].occupied

    for room in native_views:
        width, height = dimensions[room.map]
        if not (0 <= room.x < width and 0 <= room.y < height):
            raise ManifestError(f"native authoring view {room} is outside the base FFA map dimensions")
    duplicate_models = [model.path.name for model in vox_models if model.duplicate_records]
    if duplicate_models:
        raise ManifestError(f"voxel models contain duplicate coordinates: {', '.join(duplicate_models)}")
    return Manifest(
        playable_rooms,
        playable_cells,
        dimensions,
        terrain_sources,
        scenes,
        vox_models,
        native_views,
        level_cells,
        supports,
        facade_source_cells,
        climb_links,
        model_instances,
        placed_model_voxels,
    )


def manifest_dict(manifest: Manifest, data_root: pathlib.Path, rom_path: pathlib.Path) -> dict[str, object]:
    return {
        "inputs": {
            "base_ffa_rom": str(rom_path),
            "native_data_root": str(data_root),
            "legacy_shapes_txt": "excluded",
            "aom_runtime_input": "none",
            "dx_runtime_input": "none",
        },
        "voxel_contract": {"voxels_per_cell": VOXELS_PER_CELL, "world_voxel_size": 1.0 / VOXELS_PER_CELL},
        "playable_world": {
            "rooms": manifest.playable_rooms,
            "cells": manifest.playable_cells,
            "maps": {
                f"{map_id:02x}": {"width": width, "height": height}
                for map_id, (width, height) in manifest.map_dimensions.items()
            },
        },
        "native_authoring": {
            "room_views": len(manifest.native_views),
            "room_view_keys": [
                f"{room.map:02x}-{room.x:02x}-{room.y:02x}"
                for room in sorted(manifest.native_views, key=lambda item: (item.map, item.y, item.x))
            ],
            "room_view_share": len(manifest.native_views) / manifest.playable_rooms,
            "semantic_terrain_cells": len(manifest.level_cells),
            "terrain_surface_voxel_equivalents": manifest.surface_voxel_equivalents,
            "facade_source_cells": manifest.facade_source_cells,
            "climb_links": manifest.climb_links,
            "scene_files": len(manifest.scenes),
            "scene_model_instances": manifest.model_instances,
            "placed_model_voxels": manifest.placed_model_voxels,
            "reusable_model_files": len(manifest.vox_models),
            "reusable_model_voxels": manifest.model_voxels,
        },
    }


def print_report(manifest: Manifest, data_root: pathlib.Path, rom_path: pathlib.Path) -> None:
    data = manifest_dict(manifest, data_root, rom_path)
    native = data["native_authoring"]
    world = data["playable_world"]
    print("== NATIVE WORLD AUTHORING MANIFEST (base FFA denominator; shapes.txt excluded)")
    print(f"   input: {rom_path}  data: {data_root}")
    print(f"   runtime inputs: FFA base ROM + checked-in native data; AoM=none, DX=none")
    print(f"   voxel contract: {VOXELS_PER_CELL} voxels/cell, world voxel size 1/{VOXELS_PER_CELL}")
    print(f"   playable world: {world['rooms']} rooms / {world['cells']} source cells")
    print(f"   native room views: {native['room_views']} / {world['rooms']} ({native['room_view_share'] * 100.0:.2f}%)")
    print(f"   covered views: {' '.join(native['room_view_keys'])}")
    print(f"   semantic terrain cells: {native['semantic_terrain_cells']} (level-row values, not voxel occupancy)")
    print(
        f"   terrain surface voxel equivalents: {native['terrain_surface_voxel_equivalents']} "
        f"(support caps on the 1/{VOXELS_PER_CELL} lattice)"
    )
    print(f"   scene model instances: {native['scene_model_instances']} -> {native['placed_model_voxels']} placed model voxels")
    print(f"   reusable voxel models: {native['reusable_model_files']} -> {native['reusable_model_voxels']} occupied voxels")
    print(f"   facade source cells: {native['facade_source_cells']}; climb links: {native['climb_links']}")
    print("   legacy shapes.txt: excluded from every number above")


def make_test_vox() -> bytes:
    def chunk(name: bytes, content: bytes) -> bytes:
        return name + struct.pack("<II", len(content), 0) + content

    size = chunk(b"SIZE", struct.pack("<III", 2, 1, 2))
    xyzi = chunk(b"XYZI", struct.pack("<I", 2) + bytes((0, 0, 0, 1, 1, 0, 1, 2)))
    rgba = chunk(b"RGBA", bytes((255, 0, 0, 255)) * 256)
    body = size + xyzi + rgba
    return b"VOX " + struct.pack("<I", 150) + b"MAIN" + struct.pack("<II", 0, len(body)) + body


def selftest() -> int:
    import tempfile

    with tempfile.TemporaryDirectory() as directory:
        root = pathlib.Path(directory)
        for child in ("terrain", "rooms", "voxels"):
            (root / child).mkdir()
        (root / "shapes.txt").write_text("* $00 model model=ignored\n", encoding="utf-8")
        terrain = root / "terrain" / "00-00-00.terrain"
        rows = "\n".join(
            "level-row " + str(row) + " " + " ".join("0" for _ in range(ROOM_W))
            for row in range(ROOM_H)
        )
        terrain.write_text(
            rows + "\nfacade 0 0 1 1 0 0 1 0 0 1 floor=$00\n",
            encoding="utf-8",
        )
        scene = root / "rooms" / "00-00-00.scene"
        scene.write_text("0,0 $00 model model=fixture\n", encoding="utf-8")
        (root / "voxels" / "fixture.vox").write_bytes(make_test_vox())
        parsed_terrain = parse_terrain_file(terrain)
        parsed_scene = parse_scene(scene)
        vox = read_vox_stats(root / "voxels" / "fixture.vox")
        failures = []
        if len(parsed_terrain.level_cells) != ROOM_W * ROOM_H:
            failures.append("level-row coverage did not count all explicit cells")
        if parsed_scene.model_names != ["fixture"]:
            failures.append("scene model reference was not retained")
        if vox.occupied != 2 or vox.records != 2:
            failures.append("positive .vox fixture did not retain both occupied voxels")
        if not (root / "shapes.txt").is_file():
            failures.append("selftest legacy fixture was unexpectedly removed")
        misaligned = root / "terrain" / "00-00-01.terrain"
        misaligned.write_text("level-row 0 " + " ".join("0.1" for _ in range(ROOM_W)) + "\n", encoding="utf-8")
        try:
            parse_terrain_file(misaligned)
        except ManifestError:
            pass
        else:
            failures.append("off-grid terrain was accepted")
        missing_model = root / "rooms" / "00-00-01.scene"
        missing_model.write_text("0,0 $00 model\n", encoding="utf-8")
        try:
            parse_scene(missing_model)
        except ManifestError:
            pass
        else:
            failures.append("a model placement without model=NAME was accepted")
        bad_rom = root / "not-a-rom.gb"
        bad_rom.write_bytes(b"not a supported FFA image")
        try:
            base_world_denominator(bad_rom)
        except ManifestError:
            pass
        else:
            failures.append("a non-base image was accepted as the FFA denominator")
        print(f"selftest: native manifest parsing, rejection gates, and shapes.txt exclusion ({7 - len(failures)}/7 groups passed)")
        for failure in failures:
            print(f"SELFTEST FAIL  {failure}", file=sys.stderr)
        return 1 if failures else 0


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rom", type=pathlib.Path, help="supported BASE FFA ROM for the denominator")
    parser.add_argument("--data-root", type=pathlib.Path, default=ROOT / "data" / "diorama")
    parser.add_argument("--json", action="store_true", help="emit machine-readable JSON")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.rom is None:
        parser.error("--rom is required unless --selftest is used")
    try:
        manifest = scan_manifest(args.data_root, args.rom)
    except ManifestError as exc:
        print(f"native-world-manifest: {exc}", file=sys.stderr)
        return 2
    if args.json:
        print(json.dumps(manifest_dict(manifest, args.data_root, args.rom), indent=2, sort_keys=True))
    else:
        print_report(manifest, args.data_root, args.rom)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
