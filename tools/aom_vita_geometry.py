"""Decode AoM/Vita map geometry and resolve active-room ownership for connected views.

SMDL vertices are already in world coordinates, but adjacent room files are mutually exclusive room
states and can overlap far outside their nominal cells. A connected mosaic therefore decodes the
complete map, clips each mesh to the world cell that activates it, and never adds a room translation.
"""
from __future__ import annotations

import importlib.util
import pathlib
import re
import sys

from geometry_preview import Mesh, clip_meshes
from terrain_topology import parse_scol, Triangle


def load_module(name: str, path: pathlib.Path):
    if not path.is_file():
        raise ValueError(f"required AoM parser does not exist: {path}")
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ValueError(f"cannot import AoM parser: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def map_entries(entries, map_index: int, suffix: str):
    pattern = re.compile(rf"sk1/M{map_index:04d}_(\d\d)_(\d\d)\.{suffix}")
    matches = []
    coordinates = set()
    for entry in entries:
        match = pattern.fullmatch(entry[0])
        if match is None:
            continue
        coordinate = int(match.group(1)), int(match.group(2))
        if coordinate in coordinates:
            raise ValueError(f"duplicate AoM map geometry cell {coordinate} for M{map_index:04d}")
        coordinates.add(coordinate)
        matches.append((coordinate, entry))
    if not matches:
        raise ValueError(f"archive contains no M{map_index:04d} .{suffix} geometry")
    width = max(x for x, _ in coordinates) + 1
    height = max(y for _, y in coordinates) + 1
    expected = {(x, y) for y in range(height) for x in range(width)}
    if coordinates != expected:
        missing = min(expected - coordinates) if expected - coordinates else None
        raise ValueError(f"M{map_index:04d} .{suffix} geometry is sparse: matched {len(coordinates)}/"
                         f"{width * height} cells; first missing: {missing}")
    return [entry for _, entry in sorted(matches)], width, height


def clip_visual_room_ownership(meshes: list[Mesh], map_index: int, room_width: float, room_depth: float,
                               map_width: int, map_height: int) -> list[Mesh]:
    """Retain each room-state mesh only inside the cell that activates that room."""
    pattern = re.compile(rf"M{map_index:04d}_(\d\d)_(\d\d)")
    result = []
    seen = set()
    for mesh in meshes:
        match = pattern.fullmatch(mesh.name)
        if match is None:
            raise ValueError(f"unexpected M{map_index:04d} visual mesh name: {mesh.name}")
        x, y = int(match.group(1)), int(match.group(2))
        if not (0 <= x < map_width and 0 <= y < map_height):
            continue
        if (x, y) in seen:
            raise ValueError(f"duplicate active-room visual mesh at {(x, y)}")
        seen.add((x, y))
        bounds = (x * room_width, y * room_depth, (x + 1) * room_width, (y + 1) * room_depth)
        try:
            result.extend(clip_meshes([mesh], bounds))
        except ValueError as error:
            raise ValueError(f"{mesh.name} has no geometry inside its active room cell") from error
    expected = map_width * map_height
    if len(seen) != expected:
        raise ValueError(f"active-room visual ownership covered {len(seen)}/{expected} cells")
    return result


def extract_visual_meshes(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int = 0) \
        -> tuple[list[Mesh], int, tuple[int, int]]:
    asset_tools = aom_repo / "tools" / "asset"
    mpk = load_module("aom_vita_mpk", asset_tools / "mpk.py")
    smdl = load_module("aom_vita_smdl", asset_tools / "smdl.py")
    meshes = []
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches, map_width, map_height = map_entries(entries, map_index, "smdl")
        for path, _, offset, compressed, unpacked in matches:
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            model = smdl.parse(data)
            vertices = tuple(tuple(float(value) for value in point)
                             for point in smdl.positions(data, model))
            indices = smdl.indices(data, model)
            if not vertices or not indices or len(indices) % 3:
                raise ValueError(f"{path}: empty or non-triangular visual mesh")
            faces = tuple(tuple(indices[index:index + 3]) for index in range(0, len(indices), 3))
            meshes.append(Mesh(pathlib.Path(path).stem, vertices, faces))
    return meshes, entry_count, (map_width, map_height)


def extract_collision_rooms(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int = 0) \
        -> tuple[dict[str, list[Triangle]], int, tuple[int, int]]:
    mpk = load_module("aom_vita_collision_mpk", aom_repo / "tools" / "asset" / "mpk.py")
    rooms = {}
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches, map_width, map_height = map_entries(entries, map_index, "scol")
        for path, _, offset, compressed, unpacked in matches:
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            triangles = parse_scol(data)
            name = pathlib.Path(path).stem
            if name in rooms:
                raise ValueError(f"duplicate AoM collision room {name}")
            rooms[name] = triangles
    if not rooms:
        raise ValueError(f"M{map_index:04d} collision decode produced no rooms")
    return rooms, entry_count, (map_width, map_height)


def extract_collision_meshes(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int = 0) \
        -> tuple[list[Mesh], int, tuple[int, int]]:
    rooms, entry_count, grid = extract_collision_rooms(archive, aom_repo, map_index)
    meshes = []
    for name, triangles in rooms.items():
        vertices = []
        faces = []
        for triangle in triangles:
            start = len(vertices)
            vertices.extend((triangle.a, triangle.b, triangle.c))
            faces.append((start, start + 1, start + 2))
        if faces:
            meshes.append(Mesh(name, tuple(vertices), tuple(faces)))
    if not meshes:
        raise ValueError(f"M{map_index:04d} collision decode produced no triangles")
    return meshes, entry_count, grid
