"""Reads Adventures of Mana's rooms and textures out of the user's own copy of the game, as data: nothing in it is ever run.

The APK holds sk1.mpk, an LH-compressed archive (a 16-byte header, a directory of 256-byte records, the entries), and the engine,
whose roomInfo_NN tables say where each room lies. A room model (Smd3) is fifteen sections of (count, offset): the materials, the
groups of triangles, one vertex buffer (place, baked light, texture place), one index
buffer and the names of the textures. A texture (mtex) is 128 bytes of header and plain RGBA, smaller copies after it. Trees, pots and
whatever else stands in a room are models of their own with their own textures (stex); a room's odt lists which stand where, by a
number that a table in the engine gives a name.
"""

from __future__ import annotations

import math
import re
import struct
import zipfile
from copy import copy
from pathlib import Path

import numpy as np

ARCHIVE, ENGINE = "assets/sk1/sk1.mpk", "lib/arm64-v8a/libmcfandroid.so"
UNITS_PER_CELL = 30.0
MATERIALS, GROUPS, VERTICES, INDICES, STRINGS = 0, 4, 6, 7, 8
# What moves has its joints after these.
VERTEX_FIELDS = {"names": ["at", "light", "uv"], "formats": [("<f4", 3), ("u1", 4), ("<f4", 2)], "offsets": [0, 12, 16]}
ROOM_TYPES, ROOM_GRID, ROOM_RECORDS, ROOM_RECORD = 0x04, 0x84, 0x8C, 0x88
TEXTURE_HEADER, TEXTURE_ENTRY, MATERIAL_BYTES = 128, 256, 80
OBJECT_NAME, OBJECT_NUMBER = re.compile(rb"O\d{4}_\d\d(?=\0)"), -132
OBJECTS_START, OBJECT_BYTES = 64, 192


class Bits:
    def __init__(self, data: bytes) -> None:
        self.data, self.position, self.buffer, self.count = data, 0, 0, 0

    def take(self, width: int) -> int:
        while self.count < width:
            self.buffer = self.buffer << 8 | (self.data[self.position] if self.position < len(self.data) else 0)
            self.position += 1
            self.count += 8
        self.count -= width
        value = self.buffer >> self.count
        self.buffer &= (1 << self.count) - 1
        return value


class Code:
    """A canonical prefix code, or one symbol that costs no bits."""

    def __init__(self, lengths: list[int], single: int | None = None) -> None:
        self.single, self.symbols, self.longest, code = single, {}, max(lengths, default=0), 0
        for length in range(1, self.longest + 1):
            for symbol, its_length in enumerate(lengths):
                if its_length == length:
                    self.symbols[length, code] = symbol
                    code += 1
            code <<= 1

    def read(self, bits: Bits) -> int:
        if self.single is not None:
            return self.single
        code = 0
        for length in range(1, self.longest + 1):
            code = code << 1 | bits.take(1)
            symbol = self.symbols.get((length, code))
            if symbol is not None:
                return symbol
        raise ValueError("the archive holds an invalid prefix code")


def read_code(bits: Bits, width: int, gap_after: int) -> Code:
    count = bits.take(width)
    if count == 0:
        return Code([], bits.take(width))
    lengths: list[int] = []
    while len(lengths) < count:
        length = bits.take(3)
        while length >= 7 and bits.take(1):
            length += 1
        lengths.append(length)
        if len(lengths) == gap_after:
            lengths += [0] * bits.take(2)
    return Code(lengths)


def read_literals(bits: Bits) -> Code:
    lengths_code = read_code(bits, 5, 3)
    count = bits.take(9)
    if count == 0:
        return Code([], bits.take(9))
    lengths: list[int] = []
    while len(lengths) < count:
        symbol = lengths_code.read(bits)
        if symbol > 2:
            lengths.append(symbol - 2)
        else:
            lengths += [0] * (1 if symbol == 0 else bits.take(4) + 3 if symbol == 1 else bits.take(9) + 20)
    return Code(lengths)


def unpack(data: bytes, size: int) -> bytes:
    bits, output, left = Bits(data), bytearray(), 0
    literals = distances = Code([], 0)
    while len(output) < size:
        if left == 0:
            left, literals, distances = bits.take(16), read_literals(bits), read_code(bits, 4, -1)
        left -= 1
        symbol = literals.read(bits)
        if symbol < 256:
            output.append(symbol)
            continue
        distance = distances.read(bits)
        if distance:
            distance = bits.take(distance - 1) + (1 << distance - 1)
        start = len(output) - distance - 1
        if start < 0:
            raise ValueError("the archive copies from before its start")
        for index in range(start, start + symbol - 253):
            output.append(output[index])
    return bytes(output[:size])


def exported(engine: bytes, wanted: str) -> int | None:
    """Where in the file a symbol of the engine (little-endian ELF64) lies."""
    programs, sections = struct.unpack_from("<QQ", engine, 0x20)
    program_size, program_count, section_size, section_count = struct.unpack_from("<4H", engine, 0x36)
    table = [struct.unpack_from("<IIQQQQIIQQ", engine, sections + index * section_size) for index in range(section_count)]
    symbols = next(section for section in table if section[1] == 11)
    names = table[symbols[6]][4]
    for index in range(symbols[5] // 24):
        name, _, _, section, value, _ = struct.unpack_from("<IBBHQQ", engine, symbols[4] + index * 24)
        if section and engine.startswith(wanted.encode() + b"\0", names + name):
            for program in range(program_count):
                kind, _, offset, address, _, size = struct.unpack_from("<IIQQQQ", engine, programs + program * program_size)
                if kind == 1 and address <= value < address + size:
                    return value - address + offset
    return None


class Room:
    """One room: where its corner lies on its map and its size, both in cells, and its model's name."""

    def __init__(self, x: int, z: int, width: float, depth: float, name: str) -> None:
        self.x, self.z, self.name = x, z, name
        self.width, self.depth = width / UNITS_PER_CELL, depth / UNITS_PER_CELL
        self.left, self.top = x * self.width, z * self.depth


class Model:
    """Triangles as arrays: corners in cells (n, 3, 3), texture places (n, 3, 2), baked light (n, 3, 4), texture (n)."""

    def __init__(self, data: bytes, listed: list[str] | None = None) -> None:
        """`listed` are the textures the model's materials count in, where the model is a room's."""
        if data[:4] != b"Smd3":
            raise ValueError("not a room model")
        sections = [struct.unpack_from("<2I", data, 8 + index * 8) for index in range(15)]
        strings = data[sections[STRINGS][1]:].split(b"\0")
        named = [strings[2 * index + 1].decode("latin-1").replace("\\", "/").rsplit("/", 1)[-1].rsplit(".", 1)[0]
                 for index in range(sections[MATERIALS][0])]
        # A material may have a second texture, which shows where the first fades out.
        used = [struct.unpack_from("<2i", data, sections[MATERIALS][1] + index * MATERIAL_BYTES + 16) for index in range(len(named))]
        self.textures = [listed[first] for first, _ in used] if listed else named
        self.under = [listed[second] if listed and 0 <= second != first else None for first, second in used]
        count, offset, stride, _ = struct.unpack_from("<4I", data, sections[VERTICES][1])
        vertices = np.frombuffer(data, np.dtype({**VERTEX_FIELDS, "itemsize": stride}), count, offset)
        count, offset, _, _ = struct.unpack_from("<4I", data, sections[INDICES][1])
        indices, order, textures = np.frombuffer(data, "<u2", count, offset), [], []
        for group in range(sections[GROUPS][0]):
            material, length, start = struct.unpack_from("<3I", data, sections[GROUPS][1] + group * 32)
            order.append(indices[start // 2:start // 2 + length])
            textures.append(np.full(length // 3, material))
        corners = np.concatenate(order).reshape(-1, 3)
        self.corners: np.ndarray = vertices["at"][corners] / UNITS_PER_CELL
        self.uv = vertices["uv"][corners]
        self.light = vertices["light"][corners]
        self.texture = np.concatenate(textures)

    def standing_at(self, at: tuple[float, float, float], turn: float) -> Model:
        """The same thing, turned about its middle and put somewhere."""
        copy_of_it, angle = copy(self), math.radians(turn)
        x, z = self.corners[..., 0], self.corners[..., 2]
        copy_of_it.corners = np.stack([x * math.cos(angle) + z * math.sin(angle), self.corners[..., 1],
                                       z * math.cos(angle) - x * math.sin(angle)], -1) + np.array(at, np.float32)
        return copy_of_it


class Archive:
    def __init__(self, apk_path: Path) -> None:
        with zipfile.ZipFile(apk_path) as apk:
            self.data, self.engine = apk.read(ARCHIVE), apk.read(ENGINE)
        magic, count, directory_size, start = struct.unpack_from("<4s3I", self.data)
        if magic != b"mcfa" or count >> 24 != 1:
            raise ValueError("not the archive this reads")
        size = (count & 0xFFFFFF) * 256
        directory = unpack(self.data[16:16 + directory_size], size) if directory_size else self.data[16:16 + size]
        self.entries = {}
        for at in range(0, size, 256):
            flags, offset, packed, unpacked = struct.unpack_from("<4I", directory, at + 0xF0)
            self.entries[directory[at:at + 0xF0].split(b"\0")[0].decode("latin-1")] = flags, offset + start, packed, unpacked
        self.textures: dict[str, np.ndarray] = {}
        self.objects = {struct.unpack_from("<I", self.engine, found.start() + OBJECT_NUMBER)[0]: found[0].decode()
                        for found in OBJECT_NAME.finditer(self.engine)}
        self.standing: dict[str, Model] = {}

    def read(self, name: str) -> bytes:
        flags, offset, packed, size = self.entries[name]
        return unpack(self.data[offset:offset + packed], size) if flags & 1 else self.data[offset:offset + size]

    def rooms(self, map_index: int) -> list[Room]:
        """Every room of a map that has a model."""
        start = exported(self.engine, f"roomInfo_{map_index:02d}")
        if start is None:
            return []
        types = [struct.unpack_from("<2f", self.engine, start + ROOM_TYPES + index * 16) for index in range(8)]
        width, depth = struct.unpack_from("<2i", self.engine, start + ROOM_GRID)
        found = []
        for index in range(width * depth):
            record = start + ROOM_RECORDS + index * ROOM_RECORD
            name = self.engine[record + 8:record + ROOM_RECORD].split(b"\0")[0].decode("latin-1")
            if name + ".smdl" in self.entries:
                kind = struct.unpack_from("<i", self.engine, record)[0]
                found.append(Room(index % width, index // width, *types[kind], name))
        return found

    def model(self, room: Room) -> Model:
        data = self.read(room.name + ".stexinfo")
        listed = [data[at:at + TEXTURE_ENTRY].split(b"\0")[0].decode("latin-1") for at in range(4, len(data), TEXTURE_ENTRY)]
        return Model(self.read(room.name + ".smdl"), listed)

    def placed(self, room: Room) -> list[tuple[str, tuple[float, float, float], float]]:
        """What stands in a room: the name of its model, its place in cells and its turn in degrees."""
        if room.name + ".odt" not in self.entries:
            return []
        data, found = self.read(room.name + ".odt"), []
        for index in range(struct.unpack_from("<I", data, 4)[0]):
            _, number, x, y, z, _, turn = struct.unpack_from("<2I5f", data, OBJECTS_START + index * OBJECT_BYTES)
            name = self.objects.get(number)
            if name and f"sk1/{name}.smdl" in self.entries:
                found.append((name, (x / UNITS_PER_CELL, y / UNITS_PER_CELL, z / UNITS_PER_CELL), turn))
        return found

    def object(self, name: str) -> Model:
        if name not in self.standing:
            model = Model(self.read(f"sk1/{name}.smdl"))
            # Two models may each have a texture of the same name.
            model.textures = [f"{name}/{texture}" for texture in model.textures]
            self.textures.update({f"{name}/{texture}": pixels for texture, pixels in self.own_textures(name)})
            self.standing[name] = model
        return self.standing[name]

    def own_textures(self, name: str) -> list[tuple[str, np.ndarray]]:
        data, found = self.read(f"sk1/{name}.stex"), []
        for index in range(struct.unpack_from("<I", data, 12)[0]):
            width, height, _, offset, _, label = struct.unpack_from("<6I", data, 16 + index * 32 + 8)
            title = data[label:data.index(b"\0", label)].decode("latin-1").rsplit(".", 1)[0]
            found.append((title, np.frombuffer(data, np.uint8, width * height * 4, offset).reshape(height, width, 4)))
        return found

    def texture(self, name: str) -> np.ndarray:
        """(height, width, 4) bytes."""
        if name not in self.textures:
            data = self.read(f"sk1/{name}.mtex")
            width, height = struct.unpack_from("<2I", data, 4)
            self.textures[name] = np.frombuffer(data, np.uint8, width * height * 4, TEXTURE_HEADER).reshape(height, width, 4)
        return self.textures[name]
