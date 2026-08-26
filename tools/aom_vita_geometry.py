"""Decode complete AoM/Vita map geometry from a user-supplied MPK archive.

AoM filenames are storage ownership only: meshes routinely cross those nominal cell bounds.  Every
full-world consumer therefore decodes the complete map before spatial clipping.
"""
from __future__ import annotations

import importlib.util
import pathlib
import re
import sys

from geometry_preview import Mesh
from terrain_topology import parse_scol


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


def extract_collision_meshes(archive: pathlib.Path, aom_repo: pathlib.Path, map_index: int = 0) \
        -> tuple[list[Mesh], int, tuple[int, int]]:
    mpk = load_module("aom_vita_collision_mpk", aom_repo / "tools" / "asset" / "mpk.py")
    meshes = []
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches, map_width, map_height = map_entries(entries, map_index, "scol")
        for path, _, offset, compressed, unpacked in matches:
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            triangles = parse_scol(data)
            vertices = []
            faces = []
            for triangle in triangles:
                start = len(vertices)
                vertices.extend((triangle.a, triangle.b, triangle.c))
                faces.append((start, start + 1, start + 2))
            if faces:
                meshes.append(Mesh(pathlib.Path(path).stem, tuple(vertices), tuple(faces)))
    if not meshes:
        raise ValueError(f"M{map_index:04d} collision decode produced no triangles")
    return meshes, entry_count, (map_width, map_height)
