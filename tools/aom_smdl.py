#!/usr/bin/env python3
"""Decode an AoM room model (`M####_XX_YY.smdl`, magic `Smd3`) into textured triangles.

    uv run --frozen python tools/aom_smdl.py --selftest

Layout: `Smd3`, u32 32, then fifteen (count, offset) section pairs from byte 8. Section 0 is the
materials (80 bytes each; a material's index is its texture slot), section 3 the meshes (32 bytes:
group count, first group, name offset; a tree, a house, a stretch of ground), section 4 the groups
(32 bytes: material, index count, byte offset into the index buffer; triangle lists), section 6 one
vertex-buffer record (count, byte offset, stride, 0), section 7 one index-buffer record (count, byte
offset, element size 2, 0), section 8 the string table: a material name and its texture path per
material, then node names. A vertex starts with its world position (3 floats, AoM units).
"""

from __future__ import annotations

import argparse
import pathlib
import struct

MAGIC = b"Smd3"
SECTIONS = 15
SECTION = struct.Struct("<2I")
BUFFER = struct.Struct("<4I")
GROUP = struct.Struct("<3I")
GROUP_BYTES = 32
MATERIALS, MESHES, GROUPS, VERTICES, INDICES, STRINGS = 0, 3, 4, 6, 7, 8
MESH = struct.Struct("<2I")
MESH_BYTES = 32


class SmdlError(ValueError):
    """A model this decoder does not understand."""


def texture_name(path: str) -> str:
    """`S:/.../ground_06.tga` -> `ground_06`."""
    return path.replace("\\", "/").rsplit("/", 1)[-1].rsplit(".", 1)[0]


def parse(data: bytes) -> tuple[list[str], list[tuple]]:
    """(texture names, triangles); a triangle is (ax, ay, az, bx, by, bz, cx, cy, cz, texture, mesh)."""
    if len(data) < 8 + SECTIONS * SECTION.size or data[:4] != MAGIC:
        raise SmdlError("not an Smd3 model")
    sections = [SECTION.unpack_from(data, 8 + index * SECTION.size) for index in range(SECTIONS)]
    materials = sections[MATERIALS][0]
    strings = data[sections[STRINGS][1]:].split(b"\0")
    if len(strings) < 2 * materials:
        raise SmdlError("the string table names fewer textures than the model has materials")
    textures = [texture_name(strings[2 * index + 1].decode("latin-1")) for index in range(materials)]
    vertex_count, vertex_offset, stride, _ = BUFFER.unpack_from(data, sections[VERTICES][1])
    index_count, index_offset, element, _ = BUFFER.unpack_from(data, sections[INDICES][1])
    if element != 2 or stride < 12 or vertex_offset + vertex_count * stride > len(data) \
            or index_offset + index_count * 2 > len(data):
        raise SmdlError("vertex or index buffer lies outside the model")
    vertices = [struct.unpack_from("<3f", data, vertex_offset + index * stride) for index in range(vertex_count)]
    owner = {}
    for mesh in range(sections[MESHES][0]):
        count, first = MESH.unpack_from(data, sections[MESHES][1] + mesh * MESH_BYTES)
        for group in range(first, first + count):
            owner[group] = mesh
    if sorted(owner) != list(range(sections[GROUPS][0])):
        raise SmdlError("the meshes do not own every primitive group exactly once")
    triangles = []
    for group in range(sections[GROUPS][0]):
        material, count, start = GROUP.unpack_from(data, sections[GROUPS][1] + group * GROUP_BYTES)
        if material >= materials or count % 3 or start + count * 2 > index_count * 2:
            raise SmdlError(f"primitive group {group} names material {material} or indices outside the model")
        indices = struct.unpack_from(f"<{count}H", data, index_offset + start)
        if indices and max(indices) >= vertex_count:
            raise SmdlError(f"primitive group {group} names a vertex outside the buffer")
        for first in range(0, count, 3):
            a, b, c = (vertices[indices[first + corner]] for corner in range(3))
            triangles.append((*a, *b, *c, material, owner[group]))
    return textures, triangles


def synthetic(textures: list[str], vertices: list[tuple], groups: list[tuple[int, list[int]]]) -> bytes:
    """An Smd3 holding exactly these materials, vertices and (material, indices) groups, one mesh each."""
    header = 8 + SECTIONS * SECTION.size
    mesh_offset = header
    group_offset = mesh_offset + len(groups) * MESH_BYTES
    vertex_record = group_offset + len(groups) * GROUP_BYTES
    index_record = vertex_record + BUFFER.size
    vertex_offset = index_record + BUFFER.size
    index_offset = vertex_offset + len(vertices) * 24
    indices = [index for _, group in groups for index in group]
    string_offset = index_offset + len(indices) * 2
    sections = [(0, 0)] * SECTIONS
    sections[MATERIALS] = (len(textures), 0)
    sections[MESHES] = (len(groups), mesh_offset)
    sections[GROUPS] = (len(groups), group_offset)
    sections[VERTICES] = (1, vertex_record)
    sections[INDICES] = (1, index_record)
    sections[STRINGS] = (1, string_offset)
    data = bytearray(MAGIC + struct.pack("<I", 32))
    for pair in sections:
        data += SECTION.pack(*pair)
    for mesh in range(len(groups)):
        data += MESH.pack(1, mesh).ljust(MESH_BYTES, b"\0")
    start = 0
    for material, group in groups:
        data += GROUP.pack(material, len(group), start).ljust(GROUP_BYTES, b"\0")
        start += len(group) * 2
    data += BUFFER.pack(len(vertices), vertex_offset, 24, 0) + BUFFER.pack(len(indices), index_offset, 2, 0)
    for vertex in vertices:
        data += struct.pack("<3f", *vertex) + bytes(12)
    data += struct.pack(f"<{len(indices)}H", *indices)
    for name in textures:
        data += f"{name}_Mat\0S:/maps/{name}.tga\0".encode()
    return bytes(data)


def selftest() -> int:
    vertices = [(0.0, 0.0, 0.0), (30.0, 0.0, 0.0), (0.0, 0.0, 30.0), (0.0, 60.0, 0.0)]
    data = synthetic(["ground_02", "ground_06"], vertices, [(1, [0, 1, 3]), (0, [0, 2, 1])])
    textures, triangles = parse(data)
    assert textures == ["ground_02", "ground_06"], textures
    assert triangles == [(0.0, 0.0, 0.0, 30.0, 0.0, 0.0, 0.0, 60.0, 0.0, 1, 0),
                         (0.0, 0.0, 0.0, 0.0, 0.0, 30.0, 30.0, 0.0, 0.0, 0, 1)], triangles
    for broken in (b"Smd2" + data[4:], data[:40]):
        try:
            parse(broken)
        except SmdlError:
            continue
        raise AssertionError("a broken model decoded")
    bad_material = synthetic(["ground_02"], vertices, [(1, [0, 1, 2])])
    try:
        parse(bad_material)
    except SmdlError:
        return 0
    raise AssertionError("a group naming a missing material decoded")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("model", nargs="?", type=pathlib.Path, help="an extracted .smdl to summarize")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.model is None:
        parser.error("name a model or pass --selftest")
    textures, triangles = parse(args.model.read_bytes())
    counts = [0] * len(textures)
    for triangle in triangles:
        counts[triangle[9]] += 1
    print(" ".join(f"{name}:{count}" for name, count in zip(textures, counts)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
