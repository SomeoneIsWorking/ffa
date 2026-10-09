#!/usr/bin/env python3
"""Build one AoM map's private collision cache from the player's own AoM archive.

    uv run --frozen python tools/aom_world_import.py --archive PATH --aom-map 2
    uv run --frozen python tools/aom_world_import.py --selftest     # archive-free

`--archive` is the game's `sk1.mpk`, or an Android APK holding it as `assets/sk1/sk1.mpk`. Every
`sk1/M####_XX_YY.scol` room collision mesh of the map is decompressed, clipped to the room cell that
activates it (room (x, y) spans cells x*10..x*10+10 and y*8..y*8+8; AoM units are 30 per cell) and
written to data/generated/aom/M####.aomworld in the format tools/aom_world_cache.py reads. The grid
is the bounding box of the map's rooms; AoM interior maps are sparse and keep only the rooms they
have. Visual meshes (`.smdl`) are not decoded, so the cache holds collision only: the drafting tools
read collision, and the visual-surface fallback of tools/measure_plateau_heights.py needs the
existing M0000 cache. The digest is the SHA-256 of the `sk1.mpk` bytes. Offline maintainer use; the
output is gitignored and the product never reads it.

The archive is LH-compressed 'mcfa' MPK: a 16-byte header (magic, entry count with format byte 1
in its top byte, compressed directory size, data offset), a directory of 256-byte records (name,
then flags, offset, compressed size, size), and LH (-lh5-style, 15-bit dictionary) entries; the
decoder follows libmcfandroid.so's uncompress.
"""

from __future__ import annotations

import argparse
import hashlib
import pathlib
import re
import struct
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import aom_world_cache as cache                                         # noqa: E402

APK_MEMBER = "assets/sk1/sk1.mpk"
AOM_UNITS_PER_CELL = 30.0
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
    """The `sk1.mpk` bytes, read directly or out of an APK."""

    def __init__(self, path: pathlib.Path) -> None:
        if zipfile.is_zipfile(path):
            with zipfile.ZipFile(path) as apk:
                if APK_MEMBER not in apk.namelist():
                    raise AomImportError(f"{path.name} is a zip without {APK_MEMBER}")
                self.data = apk.read(APK_MEMBER)
        else:
            self.data = path.read_bytes()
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


def clip_axis(polygon: list[tuple], axis: int, boundary: float, keep_greater: bool) -> list[tuple]:
    output = []
    for previous, current in zip(polygon[-1:] + polygon[:-1], polygon):
        previous_in = previous[axis] >= boundary if keep_greater else previous[axis] <= boundary
        current_in = current[axis] >= boundary if keep_greater else current[axis] <= boundary
        if current_in != previous_in and abs(current[axis] - previous[axis]) > 1e-12:
            fraction = (boundary - previous[axis]) / (current[axis] - previous[axis])
            output.append(tuple(previous[i] + fraction * (current[i] - previous[i]) for i in range(3)))
        if current_in:
            output.append(current)
    return output


def clip_to_room(triangle: tuple, room_x: int, room_y: int) -> list[tuple]:
    """The triangle's part inside its room cell, fanned into triangles, normalized to FFA cells."""
    x0 = room_x * cache.ROOM_CELLS_W * AOM_UNITS_PER_CELL
    z0 = room_y * cache.ROOM_CELLS_H * AOM_UNITS_PER_CELL
    x1 = x0 + cache.ROOM_CELLS_W * AOM_UNITS_PER_CELL
    z1 = z0 + cache.ROOM_CELLS_H * AOM_UNITS_PER_CELL
    polygon = [triangle[0:3], triangle[3:6], triangle[6:9]]
    for axis, boundary, keep_greater in ((0, x0, True), (0, x1, False), (2, z0, True), (2, z1, False)):
        polygon = clip_axis(polygon, axis, boundary, keep_greater)
    normalized = [tuple(value / AOM_UNITS_PER_CELL for value in point) for point in polygon]
    return [(*normalized[0], *normalized[index], *normalized[index + 1], triangle[9])
            for index in range(1, len(normalized) - 1)]


def build(archive: Archive, aom_map: int) -> tuple[int, int, list[cache.CacheRoom]]:
    pattern = re.compile(rf"sk1/M{aom_map:04d}_(\d\d)_(\d\d)\.scol")
    rooms = []
    for name in sorted(archive.entries):
        match = pattern.fullmatch(name)
        if match is None:
            continue
        room_x, room_y = int(match.group(1)), int(match.group(2))
        collision = [clipped for triangle in parse_scol(archive.read(name))
                     for clipped in clip_to_room(triangle, room_x, room_y)]
        if not collision:
            raise AomImportError(f"{name} has no collision inside its own room cell")
        rooms.append(cache.CacheRoom(room_x, room_y, [], collision))
    if not rooms:
        raise AomImportError(f"the archive has no M{aom_map:04d} room collision")
    rooms.sort(key=lambda room: (room.y, room.x))
    return max(room.x for room in rooms) + 1, max(room.y for room in rooms) + 1, rooms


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
    clipped = clip_to_room(parsed[0], 0, 0)
    check(clipped and all(0.0 <= t[i] <= 10.0 for t in clipped for i in (0, 3, 6)),
          "a triangle crossing into room (1,0) is clipped to room (0,0)'s ten cells")
    check(all(t[9] == 1 for t in clipped), "clipping keeps the collision mask")
    check(not clip_to_room(parsed[0], 3, 0), "a triangle outside its room leaves nothing")
    for broken in (scol[:-1], b"XCol" + scol[4:]):
        try:
            parse_scol(broken)
        except AomImportError:
            continue
        raise AssertionError("a malformed SCol parsed")
    checks += 1

    rooms = [cache.CacheRoom(1, 0, [], clip_to_room(parsed[0], 1, 0))]
    path = ROOT / "scratch/aom-import/selftest.aomworld"
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        path.write_bytes(cache.encode_cache(2, 2, 1, bytes(32), rooms))
        map_index, width, height, _, read = cache.read_cache(path)
        check((map_index, width, height, len(read)) == (2, 2, 1, 1) and read[0].x == 1,
              "a sparse cache (one room of a 2x1 grid) round-trips through the reader")
        sparse = cache.Registration(0x0E, 2, {(1, 0): (1, 0)}, "selftest")
        check(len(cache.read_registered_cache(sparse, path)[1]) == 1, "a registration reads its rooms")
        moved = cache.read_registered_cache(cache.Registration(0x02, 2, {(0, 1): (1, 0)}, "selftest"), path)[1]
        check((moved[0].x, moved[0].y) == (0, 1)
              and all(0.0 <= t[i] <= 10.0 and 8.0 <= t[i + 2] <= 16.0 for t in moved[0].collision for i in (0, 3, 6)),
              "a registration places an AoM room on another FFA room by whole rooms")
        try:
            cache.read_registered_cache(cache.Registration(0x0E, 2, {(0, 0): (0, 0)}, "selftest"), path)
        except cache.CacheError:
            checks += 1
        else:
            raise AssertionError("a registration missing from the cache was accepted")
    finally:
        path.unlink(missing_ok=True)
    print(f"aom world import selftest: {checks}/{checks} checks passed (LH block, SCol parse and refusals, "
          f"room clipping, sparse cache round trip, registration)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--archive", type=pathlib.Path, help="sk1.mpk, or an APK holding it")
    parser.add_argument("--aom-map", type=int, help="AoM map number (M####)")
    parser.add_argument("--output", type=pathlib.Path, help="default data/generated/aom/M####.aomworld")
    parser.add_argument("--replace", action="store_true", help="overwrite an existing cache")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.archive is None or args.aom_map is None:
        parser.error("--archive and --aom-map are required unless --selftest is used")
    output = args.output or cache.CACHE_DIR / f"M{args.aom_map:04d}.aomworld"
    try:
        if output.exists() and not args.replace:
            raise AomImportError(f"{output} exists; pass --replace (an existing cache may hold visual meshes "
                               f"this collision-only import cannot rebuild)")
        archive = Archive(args.archive)
        width, height, rooms = build(archive, args.aom_map)
        digest = archive.digest()
        encoded = cache.encode_cache(args.aom_map, width, height, digest, rooms)
    except (OSError, zipfile.BadZipFile, struct.error, AomImportError, cache.CacheError) as error:
        print(f"error: {error} - WROTE NOTHING", file=sys.stderr)
        return 2
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(encoded)
    cache.read_cache(output)
    print(f"wrote {output}: M{args.aom_map:04d} {width}x{height} grid, {len(rooms)} rooms "
          f"({' '.join(f'({room.x},{room.y})' for room in rooms)}), "
          f"{sum(len(room.collision) for room in rooms)} collision triangles, archive sha256 "
          f"{digest.hex()[:16]}...")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
