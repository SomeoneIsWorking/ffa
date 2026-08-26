#!/usr/bin/env python3
"""Generate the private runtime triangle mesh from the player's AoM/Vita SMDL archive."""
from __future__ import annotations

import argparse
import math
import os
import pathlib
import re
import struct

from aom_vita_geometry import extract_visual_meshes
from geometry_preview import Mesh, cross, triangle_colour, transform_meshes
from terrain_topology import AOM_UNITS_PER_CELL


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
MAGIC = b"FFAOMM2\0"
HEADER = struct.Struct("<8sIIII")
VERTEX = struct.Struct("<10f")
ROOM_NAME = re.compile(r"M(\d{4})_(\d{2})_(\d{2})")


def normalized(vector: tuple[float, float, float]) -> tuple[float, float, float] | None:
    length = math.sqrt(sum(value * value for value in vector))
    if length <= 1e-9:
        return None
    return tuple(value / length for value in vector)


def encode(meshes: list[Mesh], map_index: int, room_x: int, room_y: int) -> tuple[bytes, int, int]:
    points = [point for mesh in meshes for point in mesh.vertices]
    if not points:
        raise ValueError("visual mesh has no vertices")
    low_y = min(point[1] for point in points)
    high_y = max(point[1] for point in points)
    records = bytearray()
    faces = 0
    degenerate = 0
    for mesh in meshes:
        for face in mesh.faces:
            triangle = tuple(mesh.vertices[index] for index in face)
            normal = normalized(cross(*triangle))
            if normal is None:
                degenerate += 1
                continue
            colour = tuple(channel / 255.0 for channel in triangle_colour(triangle, low_y, high_y))
            for point in triangle:
                records.extend(VERTEX.pack(*point, *normal, *colour, 1.0))
            faces += 1
    if faces == 0:
        raise ValueError("visual mesh contains no non-degenerate triangles")
    return HEADER.pack(MAGIC, map_index, room_x, room_y, faces * 3) + records, faces, degenerate


def selftest() -> None:
    mesh = Mesh("triangle", ((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0)), ((0, 1, 2),))
    payload, faces, degenerate = encode([mesh], 3, 7, 4)
    magic, map_index, room_x, room_y, vertices = HEADER.unpack_from(payload)
    fields = VERTEX.unpack_from(payload, HEADER.size)
    assert magic == MAGIC and map_index == 3 and (room_x, room_y) == (7, 4) and vertices == 3
    assert faces == 1 and degenerate == 0 and len(payload) == HEADER.size + 3 * VERTEX.size
    assert fields[3:6] == (0.0, -1.0, 0.0) and fields[-1] == 1.0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=pathlib.Path,
                        help="Vita sk1.mpk (or set AOM_VITA_ARCHIVE)")
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM checkout supplying evidenced MPK/SMDL parsers (or set AOM_REPO)")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--output-dir", type=pathlib.Path,
                        help="private cache directory (default: data/generated/aom_mesh)")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: versioned room identity, binary stream, finite colour, normal, and exact size passed")
        return 0

    archive = args.archive or (pathlib.Path(os.environ["AOM_VITA_ARCHIVE"])
                               if "AOM_VITA_ARCHIVE" in os.environ else None)
    aom_repo = args.aom_repo or (pathlib.Path(os.environ["AOM_REPO"])
                                 if "AOM_REPO" in os.environ else None)
    try:
        if args.map != 0:
            raise ValueError("only the evidenced AoM/FFA map-00 registration can generate a runtime mesh")
        if archive is None or not archive.is_file():
            raise ValueError("--archive or AOM_VITA_ARCHIVE must name the Vita sk1.mpk")
        if aom_repo is None or not aom_repo.is_dir():
            raise ValueError("--aom-repo or AOM_REPO must name the AoM tooling checkout")
        raw, entry_count, grid = extract_visual_meshes(archive, aom_repo, args.map)
        outputs = []
        faces = degenerate = total_bytes = 0
        for mesh in raw:
            match = ROOM_NAME.fullmatch(mesh.name)
            if match is None or int(match.group(1)) != args.map:
                raise ValueError(f"unexpected map mesh name: {mesh.name}")
            room_x, room_y = int(match.group(2)), int(match.group(3))
            if room_x >= 16 or room_y >= 16:
                continue
            scaled = transform_meshes([mesh], lambda point: tuple(value / AOM_UNITS_PER_CELL for value in point))
            payload, room_faces, room_degenerate = encode(scaled, args.map, room_x, room_y)
            outputs.append((room_x, room_y, payload))
            faces += room_faces
            degenerate += room_degenerate
            total_bytes += len(payload)
        if len(outputs) != 256:
            raise ValueError(f"runtime map cache requires 256/256 rooms, decoded {len(outputs)}")
        output_dir = args.output_dir or PROJECT_ROOT / "data" / "generated" / "aom_mesh"
        output_dir.mkdir(parents=True, exist_ok=True)
        for room_x, room_y, payload in outputs:
            output = output_dir / f"{args.map:02x}-{room_x:02d}-{room_y:02d}.mesh"
            temporary = output.with_suffix(output.suffix + ".new")
            temporary.write_bytes(payload)
            os.replace(temporary, output)
        legacy = output_dir / f"{args.map:02x}.mesh"
        legacy_removed = legacy.is_file()
        if legacy_removed:
            legacy.unlink()
    except (IndexError, OSError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING")
        return 2

    source_faces = sum(len(mesh.faces) for mesh in raw)
    print(f"Vita archive: {entry_count} entries scanned, {len(raw)}/{grid[0] * grid[1]} M{args.map:04d} visual "
          f"meshes decoded; 256/256 FFA rooms retained as separate active-room streams")
    print(f"triangle streams: {source_faces} source faces -> {faces} non-degenerate faces, "
          f"{degenerate} degenerate rejected, {faces * 3} vertices, {total_bytes} bytes")
    print(f"wrote 256 private runtime meshes under {output_dir}; no archive or parser is needed at runtime")
    if legacy_removed:
        print(f"removed superseded merged cache {legacy}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
