#!/usr/bin/env python3
"""Build one AoM map's private collision cache and room links from the player's own AoM copy.

    uv run --frozen python tools/aom_world_import.py --archive PATH --aom-map 2
    uv run --frozen python tools/aom_world_import.py --selftest     # archive-free

`--archive` is the Android APK (it holds `assets/sk1/sk1.mpk` and the engine,
`lib/arm64-v8a/libmcfandroid.so`), or a bare `sk1.mpk` with `--engine` naming that library. The
engine's `roomInfo_NN` table (tools/aom_engine_rooms.py) lists the map's rooms and places each one:
room (x, y) spans its own type's width and depth from (x*W, y*H), so 330x270 cave rooms and a
600x240 arena keep their real extent. Each listed room's `sk1/M####_XX_YY.scol` collision is
decompressed, clipped to that extent, normalized to cells (30 AoM units) and stored with its local
origin at cell (x*10, y*8): a 10x8 room is exactly the map-absolute cell grid, a larger one runs past
it, and tools/aom_world_cache.py places registered windows from there. The room scripts' event boxes
and room loads (tools/aom_room_links.py) go to M####.aomlinks.json beside the cache, and each room's
`.smdl` model (tools/aom_smdl.py) with its `.odt` object placements, clipped and framed like its
collision, goes to M####.aomsurfaces (tools/aom_surfaces.py). An `.odt` is a u32 version 2, a u32
count, 192-byte records (u32 1 and the object's kind number at +56, its position in AoM units at
+64) and a 56-byte trailer; the kind resolves to a model inside the engine (not decoded), so the
per-map surface table names each kind.

All outputs are written to data/generated/aom/. An existing cache is kept when its collision equals
the rebuild bit for bit (M0000's cache also holds visual meshes this import does not decode) and
refused otherwise unless `--replace`. The digest is the SHA-256 of the `sk1.mpk` bytes. Offline
maintainer use; the outputs are gitignored and the product never reads them.

The archive is LH-compressed 'mcfa' MPK: a 16-byte header (magic, entry count with format byte 1
in its top byte, compressed directory size, data offset), a directory of 256-byte records (name,
then flags, offset, compressed size, size), and LH (-lh5-style, 15-bit dictionary) entries; the
decoder follows libmcfandroid.so's uncompress.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import struct
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import aom_engine_rooms as engine_rooms                                 # noqa: E402
import aom_room_links as room_links                                     # noqa: E402
import aom_smdl                                                         # noqa: E402
import aom_surfaces as surfaces                                         # noqa: E402
import aom_world_cache as cache                                         # noqa: E402

APK_MEMBER = "assets/sk1/sk1.mpk"
AOM_UNITS_PER_CELL = 30.0
ODT_VERSION, ODT_HEADER, ODT_RECORD, ODT_TRAILER = 2, struct.Struct("<2I"), 192, 56
ODT_KIND, ODT_POSITION = struct.Struct("<2I"), struct.Struct("<3f")
ODT_KIND_OFFSET, ODT_POSITION_OFFSET = 56, 64
MPK_MAGIC, MPK_FORMAT = b"mcfa", 1
MPK_HEADER = struct.Struct("<4s3I")
MPK_RECORD_BYTES = 256
MPK_NAME_BYTES = 0xF0
MPK_COMPRESSED = 0x1
SCOL_MAGIC = b"SCol"
SCOL_TRIANGLE_BYTES = 40


class AomImportError(ValueError):
    """A reason no cache was written."""


# ---- LH decompression (libmcfandroid.so uncompress) -------------------------------------------

class BitReader:
    def __init__(self, data: bytes) -> None:
        self.data, self.position, self.buffer, self.count = data, 0, 0, 0

    def bits(self, width: int) -> int:
        if width == 0:
            return 0
        while self.count < width:
            byte = self.data[self.position] if self.position < len(self.data) else 0
            self.position += 1
            self.buffer = (self.buffer << 8) | byte
            self.count += 8
        self.count -= width
        value = self.buffer >> self.count
        self.buffer &= (1 << self.count) - 1
        return value


class Huffman:
    """A canonical prefix code, or a single symbol that costs no bits."""

    def __init__(self, lengths: list[int] | None, single: int | None = None) -> None:
        self.single = single
        self.codes: dict[tuple[int, int], int] = {}
        self.longest = 0
        if lengths is None:
            return
        self.longest = max(lengths, default=0)
        code = 0
        for length in range(1, self.longest + 1):
            for symbol, symbol_length in enumerate(lengths):
                if symbol_length == length:
                    self.codes[(length, code)] = symbol
                    code += 1
            code <<= 1

    def decode(self, reader: BitReader) -> int:
        if self.single is not None:
            return self.single
        code = 0
        for length in range(1, self.longest + 1):
            code = (code << 1) | reader.bits(1)
            symbol = self.codes.get((length, code))
            if symbol is not None:
                return symbol
        raise AomImportError("LH stream holds an invalid prefix code")


def read_lengths(reader: BitReader, count: int, width: int, special: int) -> Huffman:
    n = reader.bits(width)
    if n == 0:
        return Huffman(None, reader.bits(width))
    lengths, index = [0] * count, 0
    while index < n:
        length = reader.bits(3)
        if length == 7:
            while reader.bits(1):
                length += 1
        lengths[index] = length
        index += 1
        if index == special:
            index += reader.bits(2)
    return Huffman(lengths)


def lh_decompress(data: bytes, size: int) -> bytes:
    literal_count, length_symbols, literal_width, length_width = 510, 19, 9, 5
    position_symbols, position_width = 16, 4
    reader, output, block = BitReader(data), bytearray(), 0
    literals = positions = Huffman(None, 0)
    while len(output) < size:
        if block == 0:
            block = reader.bits(16)
            pretree = read_lengths(reader, length_symbols, length_width, 3)
            n = reader.bits(literal_width)
            if n == 0:
                literals = Huffman(None, reader.bits(literal_width))
            else:
                lengths, index = [0] * literal_count, 0
                while index < n:
                    code = pretree.decode(reader)
                    if code <= 2:
                        index += 1 if code == 0 else reader.bits(4) + 3 if code == 1 else reader.bits(9) + 20
                    else:
                        lengths[index] = code - 2
                        index += 1
                literals = Huffman(lengths)
            positions = read_lengths(reader, position_symbols, position_width, -1)
        block -= 1
        symbol = literals.decode(reader)
        if symbol < 256:
            output.append(symbol)
            continue
        distance = positions.decode(reader)
        if distance:
            distance = reader.bits(distance - 1) + (1 << (distance - 1))
        source = len(output) - distance - 1
        if source < 0:
            raise AomImportError("LH stream copies from before its start")
        for offset in range(symbol - 253):
            output.append(output[source + offset])
    return bytes(output[:size])


# ---- MPK archive -------------------------------------------------------------------------------

class Archive:
    """The `sk1.mpk` bytes and the engine library, read out of an APK or from two files."""

    def __init__(self, path: pathlib.Path, engine: pathlib.Path | None = None) -> None:
        self.engine = engine.read_bytes() if engine is not None else None
        if zipfile.is_zipfile(path):
            with zipfile.ZipFile(path) as apk:
                if APK_MEMBER not in apk.namelist():
                    raise AomImportError(f"{path.name} is a zip without {APK_MEMBER}")
                self.data = apk.read(APK_MEMBER)
                if self.engine is None and engine_rooms.ENGINE_MEMBER in apk.namelist():
                    self.engine = apk.read(engine_rooms.ENGINE_MEMBER)
        else:
            self.data = path.read_bytes()
        if self.engine is None:
            raise AomImportError(f"no engine library: pass the APK, or --engine with its "
                                 f"{engine_rooms.ENGINE_MEMBER}; room placement is read from it")
        if len(self.data) < MPK_HEADER.size:
            raise AomImportError("the archive is shorter than an MPK header")
        magic, count, directory_size, data_offset = MPK_HEADER.unpack_from(self.data)
        if magic != MPK_MAGIC or count >> 24 != MPK_FORMAT:
            raise AomImportError("the archive is not an 'mcfa' MPK")
        entries = count & 0xFFFFFF
        raw = self.data[MPK_HEADER.size:MPK_HEADER.size + (directory_size or entries * MPK_RECORD_BYTES)]
        directory = lh_decompress(raw, entries * MPK_RECORD_BYTES) if directory_size else raw
        self.entries: dict[str, tuple[int, int, int, int]] = {}
        for index in range(entries):
            record = directory[index * MPK_RECORD_BYTES:(index + 1) * MPK_RECORD_BYTES]
            name = record[:MPK_NAME_BYTES].split(b"\0")[0].decode("latin-1")
            flags, offset, compressed, size = struct.unpack_from("<4I", record, MPK_NAME_BYTES)
            self.entries[name] = (flags, offset + data_offset, compressed, size)

    def digest(self) -> bytes:
        return hashlib.sha256(self.data).digest()

    def read(self, name: str) -> bytes:
        flags, offset, compressed, size = self.entries[name]
        if flags & MPK_COMPRESSED:
            return lh_decompress(self.data[offset:offset + compressed], size)
        return self.data[offset:offset + size]


# ---- SCol collision ----------------------------------------------------------------------------

def parse_scol(data: bytes) -> list[tuple]:
    """(ax, ay, az, bx, by, bz, cx, cy, cz, mask) per triangle of an AoM SCol mesh, AoM units."""
    if len(data) < 52 or data[:4] != SCOL_MAGIC:
        raise AomImportError("not an SCol collision mesh")
    _, count, triangles, low, high, _, _, _, total, vectors, vector_offset, _ = struct.unpack_from("<12i", data, 4)
    if total != len(data) or triangles + count * SCOL_TRIANGLE_BYTES != vector_offset \
            or vector_offset + vectors * 12 != len(data) or not (0 <= low < vectors and 0 <= high < vectors):
        raise AomImportError("SCol header does not describe its triangle array and vector pool")
    result = []
    for index in range(count):
        offset = triangles + index * SCOL_TRIANGLE_BYTES
        points = struct.unpack_from("<3I", data, offset)
        if max(points) >= vectors:
            raise AomImportError(f"SCol triangle {index} names a vector outside the pool")
        mask = struct.unpack_from("<I", data, offset + 36)[0]
        result.append(tuple(value for point in points
                            for value in struct.unpack_from("<3f", data, vector_offset + point * 12)) + (mask,))
    return result


def parse_odt(data: bytes) -> list[tuple]:
    """A room's object placements, (kind, x, y, z) in AoM units."""
    if len(data) < ODT_HEADER.size:
        raise AomImportError("an .odt is shorter than its header")
    version, count = ODT_HEADER.unpack_from(data)
    if version != ODT_VERSION or len(data) != ODT_HEADER.size + count * ODT_RECORD + ODT_TRAILER:
        raise AomImportError(f"an .odt of version {version} with {count} records is {len(data)} bytes")
    placements = []
    for index in range(count):
        offset = ODT_HEADER.size + index * ODT_RECORD
        one, kind = ODT_KIND.unpack_from(data, offset + ODT_KIND_OFFSET)
        if one != 1:
            raise AomImportError(f".odt record {index} does not start its kind with 1")
        placements.append((kind, *ODT_POSITION.unpack_from(data, offset + ODT_POSITION_OFFSET)))
    return placements


def room_local_objects(placements: list[tuple], room: engine_rooms.EngineRoom) -> list[tuple]:
    """The placements inside the room's real extent, in cells, framed like room_local."""
    x0, z0, x1, z1 = room.extent
    dx = room.x * cache.ROOM_CELLS_W - x0 / AOM_UNITS_PER_CELL
    dz = room.y * cache.ROOM_CELLS_H - z0 / AOM_UNITS_PER_CELL
    return [(kind, x / AOM_UNITS_PER_CELL + dx, y / AOM_UNITS_PER_CELL, z / AOM_UNITS_PER_CELL + dz)
            for kind, x, y, z in placements if x0 <= x < x1 and z0 <= z < z1]


def room_local(triangles: list[tuple], room: engine_rooms.EngineRoom) -> list[tuple]:
    """The room's collision or surface triangles inside its real extent, in cells, local origin at
    (x*10, y*8); each keeps its fields after the corners (mask, or texture and mesh)."""
    x0, z0, x1, z1 = room.extent
    dx = room.x * cache.ROOM_CELLS_W - x0 / AOM_UNITS_PER_CELL
    dz = room.y * cache.ROOM_CELLS_H - z0 / AOM_UNITS_PER_CELL
    result = []
    for triangle in triangles:
        polygon = [tuple(value / AOM_UNITS_PER_CELL for value in point)
                   for point in cache.clip_polygon(triangle, x0, z0, x1, z1)]
        result += [cache.moved(clipped, dx, dz) if dx or dz else clipped
                   for clipped in cache.fan(polygon, triangle[9:])]
    return result


def build(archive: Archive, aom_map: int) -> tuple[int, int, list[cache.CacheRoom], dict, list]:
    rooms, links, models = [], {"map": aom_map, "rooms": []}, []
    for room in engine_rooms.map_rooms(archive.engine, aom_map):
        name = f"{room.name}.scol"
        # A few listed rooms (M0001 (0,5), M0013 (6,4), M0016 (1,2), M0027 (9,1)) ship no model and
        # no collision: event-only rooms with nothing to stand on.
        # M0027 (5,4) and (3,6) carry their collision seven rows above their extent; the table alone
        # does not place them, so they are listed without collision rather than guessed.
        state = "none"
        if name in archive.entries:
            collision = room_local(parse_scol(archive.read(name)), room)
            state = "placed" if collision else "outside its extent"
            if collision:
                rooms.append(cache.CacheRoom(room.x, room.y, [], collision))
        model = f"{room.name}.smdl"
        if model in archive.entries:
            textures, triangles = aom_smdl.parse(archive.read(model))
            placements = f"{room.name}.odt"
            objects = parse_odt(archive.read(placements)) if placements in archive.entries else []
            models.append(surfaces.SurfaceRoom(room.x, room.y, textures, room_local(triangles, room),
                                               room_local_objects(objects, room)))
        script = f"{room.name}.lua"
        text = archive.read(script).decode("utf-8", "replace") if script in archive.entries else ""
        links["rooms"].append({"room": [room.x, room.y], "cells": list(room.cells), "collision": state,
                               "boxes": [[*box.as_list(), [jump.as_list() for jump in jumps]]
                                         for box, jumps in room_links.room_links(text)]})
    rooms.sort(key=lambda room: (room.y, room.x))
    models.sort(key=lambda room: (room.y, room.x))
    return max(room.x for room in rooms) + 1, max(room.y for room in rooms) + 1, rooms, links, models


def links_path(aom_map: int) -> pathlib.Path:
    return cache.CACHE_DIR / f"M{aom_map:04d}.aomlinks.json"


def same_collision(path: pathlib.Path, aom_map: int, width: int, height: int, digest: bytes,
                   rooms: list[cache.CacheRoom]) -> bool:
    """Whether the cache at `path` holds exactly the collision `rooms` encode to (float32 bits)."""
    map_index, old_width, old_height, old_digest, old_rooms = cache.read_cache(path)

    def encoded(room_list):
        return [(room.x, room.y, b"".join(cache.CACHE_COLLISION_TRIANGLE.pack(*t) for t in room.collision))
                for room in room_list]

    return ((map_index, old_width, old_height, old_digest) == (aom_map, width, height, digest.hex())
            and encoded(old_rooms) == encoded(rooms))


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    # One block of three literals: an empty pre-tree, a single literal 'A' and a single position.
    bits = "0000000000000011" + "00000" + "00000" + "000000000" + "001000001" + "0000" + "0000"
    bits = bits.ljust(-(-len(bits) // 8) * 8, "0")
    stream = int(bits, 2).to_bytes(len(bits) // 8, "big")
    check(lh_decompress(stream, 3) == b"AAA", "a single-symbol LH block expands to its literals")

    vectors = [(0.0, 0.0, 0.0), (600.0, 0.0, 0.0), (0.0, 0.0, 300.0)]
    header = struct.pack("<4s12i", SCOL_MAGIC, 0, 1, 52, 0, 2, 0, 0, 0, 52 + 40 + 36, 3, 52 + 40, 0)
    triangle = struct.pack("<3I6iI", 0, 1, 2, 0, 0, 0, 0, 0, 0, 1)
    scol = header + triangle + b"".join(struct.pack("<3f", *v) for v in vectors)
    parsed = parse_scol(scol)
    check(parsed == [(0.0, 0.0, 0.0, 600.0, 0.0, 0.0, 0.0, 0.0, 300.0, 1)], "an SCol triangle parses in AoM units")
    for broken in (scol[:-1], b"XCol" + scol[4:]):
        try:
            parse_scol(broken)
        except AomImportError:
            continue
        raise AssertionError("a malformed SCol parsed")
    checks += 1

    def room(x, y, width, depth):
        return engine_rooms.EngineRoom(x, y, 0, width, depth, f"sk1/M0002_{x:02d}_{y:02d}")

    def bounds(triangles):
        return (min(t[i] for t in triangles for i in (0, 3, 6)), min(t[i] for t in triangles for i in (2, 5, 8)),
                max(t[i] for t in triangles for i in (0, 3, 6)), max(t[i] for t in triangles for i in (2, 5, 8)))

    clipped = room_local(parsed, room(0, 0, 300.0, 240.0))
    check(bounds(clipped) == (0.0, 0.0, 10.0, 8.0) and all(t[9] == 1 for t in clipped),
          "a 10x8 room's collision is clipped to its own cells and keeps its mask")
    check(not room_local(parsed, room(3, 0, 300.0, 240.0)), "a triangle outside its room leaves nothing")
    tall = [(0.0, 0.0, 270.0, 600.0, 0.0, 270.0, 0.0, 0.0, 900.0, 1)]
    check(bounds(room_local(tall, room(0, 1, 330.0, 270.0))) == (0.0, 8.0, 11.0, 17.0),
          "a 330x270 room at y 1 keeps its 11x9 extent (z 270..540) with its local origin on cell row 8")
    wide = [(2700.0, 0.0, 0.0, 3900.0, 0.0, 0.0, 2700.0, 0.0, 240.0, 1), (3900.0, 0.0, 0.0, 3900.0, 0.0, 240.0,
                                                                         2700.0, 0.0, 240.0, 1)]
    arena = room_local(wide, room(5, 0, 600.0, 240.0))
    check(bounds(arena) == (50.0, 0.0, 70.0, 8.0), "a 600x240 room at x 5 is x 3000..3600, kept 20 cells wide")

    record = bytearray(ODT_RECORD)
    struct.pack_into("<2I3f", record, ODT_KIND_OFFSET, 1, 7, 345.0, 30.0, 225.0)
    odt = ODT_HEADER.pack(ODT_VERSION, 1) + bytes(record) + bytes(ODT_TRAILER)
    check(parse_odt(odt) == [(7, 345.0, 30.0, 225.0)], "an .odt record gives its kind and AoM position")
    check(room_local_objects(parse_odt(odt), room(1, 0, 300.0, 240.0)) == [(7, 11.5, 1.0, 7.5)]
          and not room_local_objects(parse_odt(odt), room(0, 0, 300.0, 240.0)),
          "a placement is framed in its room's cells and dropped outside its extent")
    for broken in (odt[:-1], ODT_HEADER.pack(3, 1) + odt[8:]):
        try:
            parse_odt(broken)
        except AomImportError:
            continue
        raise AssertionError("a malformed .odt parsed")
    checks += 1
    rooms = [cache.CacheRoom(5, 0, [], arena), cache.CacheRoom(1, 0, [], room_local(parsed, room(1, 0, 300.0, 240.0)))]
    path = ROOT / "scratch/aom-import/selftest.aomworld"
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        path.write_bytes(cache.encode_cache(2, 6, 1, bytes(32), rooms))
        map_index, width, height, _, read = cache.read_cache(path)
        check((map_index, width, height, len(read)) == (2, 6, 1, 2) and read[0].x == 5,
              "a sparse cache round-trips through the reader")
        check(same_collision(path, 2, 6, 1, bytes(32), rooms)
              and not same_collision(path, 2, 6, 1, bytes(32), rooms[:1] + [cache.CacheRoom(1, 0, [], [])]),
              "an existing cache is recognized only when its collision is bit-identical")
        sparse = cache.Registration(0x0E, cache.identity(2, [(1, 0)]), "selftest")
        check(len(cache.read_registered_cache(sparse, path)[1]) == 1, "a registration reads its rooms")
        moved = cache.read_registered_cache(cache.Registration(0x02, cache.sources(2, {(0, 1): (1, 0)}), "selftest"),
                                            path)[1]
        low_x, low_z, high_x, high_z = bounds(moved[0].collision)
        check((moved[0].x, moved[0].y) == (0, 1) and (low_x, low_z, high_x) == (0.0, 8.0, 10.0) and high_z <= 16.0,
              "a registration places an AoM room on another FFA room")
        split = cache.Registration(0x01, {(0, 7): cache.RoomSource(2, (5, 0)),
                                          (1, 7): cache.RoomSource(2, (5, 0), (10, 2))}, "selftest")
        west, east = cache.read_registered_cache(split, path)[1]
        check(bounds(west.collision) == (0.0, 56.0, 10.0, 64.0) and bounds(east.collision) == (10.0, 56.0, 20.0, 62.0),
              "one 20x8 AoM room feeds two FFA rooms; an offset row moves the window up two cells")
        for bad in ({(0, 0): cache.RoomSource(2, (0, 0))},
                    {(0, 0): cache.RoomSource(2, (5, 0)), (1, 0): cache.RoomSource(2, (5, 0))}):
            try:
                cache.read_registered_cache(cache.Registration(0x0E, bad, "selftest"), path)
            except cache.CacheError:
                checks += 1
                continue
            raise AssertionError("a missing room or a doubled window was accepted")
    finally:
        path.unlink(missing_ok=True)
    print(f"aom world import selftest: {checks}/{checks} checks passed (LH block, SCol parse and refusals, "
          f"per-type room extents, sparse cache round trip, bit-identical keep, sub-room registration)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--archive", type=pathlib.Path, help="the APK, or sk1.mpk with --engine")
    parser.add_argument("--engine", type=pathlib.Path, help=f"{engine_rooms.ENGINE_MEMBER} beside a bare sk1.mpk")
    parser.add_argument("--aom-map", type=int, help="AoM map number (M####)")
    parser.add_argument("--output", type=pathlib.Path, help="default data/generated/aom/M####.aomworld")
    parser.add_argument("--replace", action="store_true", help="overwrite an existing cache that differs")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.archive is None or args.aom_map is None:
        parser.error("--archive and --aom-map are required unless --selftest is used")
    output = args.output or cache.CACHE_DIR / f"M{args.aom_map:04d}.aomworld"
    try:
        archive = Archive(args.archive, args.engine)
        width, height, rooms, links, models = build(archive, args.aom_map)
        digest = archive.digest()
        encoded = cache.encode_cache(args.aom_map, width, height, digest, rooms)
        kept = output.exists() and same_collision(output, args.aom_map, width, height, digest, rooms)
        if output.exists() and not kept and not args.replace:
            raise AomImportError(f"{output} differs from the rebuild; pass --replace (an existing cache may "
                                 f"hold visual meshes this collision-only import cannot rebuild)")
    except (OSError, zipfile.BadZipFile, struct.error, AomImportError, cache.CacheError,
            engine_rooms.EngineError, aom_smdl.SmdlError) as error:
        print(f"error: {error} - WROTE NOTHING", file=sys.stderr)
        return 2
    output.parent.mkdir(parents=True, exist_ok=True)
    if not kept:
        output.write_bytes(encoded)
        cache.read_cache(output)
    links_output = output.with_name(links_path(args.aom_map).name)
    links_output.write_text(json.dumps(links, indent=1) + "\n", encoding="utf-8")
    surfaces_output = output.with_name(surfaces.surfaces_path(args.aom_map).name)
    surfaces_output.write_bytes(surfaces.encode(args.aom_map, digest, models))
    print(f"{'kept' if kept else 'wrote'} {output}: M{args.aom_map:04d} {width}x{height} grid, {len(rooms)} rooms "
          f"({' '.join(f'({room.x},{room.y})' for room in rooms)}), "
          f"{sum(len(room.collision) for room in rooms)} collision triangles, archive sha256 "
          f"{digest.hex()[:16]}...; wrote {links_output.name}, {surfaces_output.name} "
          f"({sum(len(room.triangles) for room in models)} surface triangles), "
          f"{sum(len(r['boxes']) for r in links['rooms'])} event boxes; rooms without collision: "
          + (" ".join(f"({r['room'][0]},{r['room'][1]}) {r['collision']}" for r in links["rooms"]
                      if r["collision"] != "placed") or "none"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
