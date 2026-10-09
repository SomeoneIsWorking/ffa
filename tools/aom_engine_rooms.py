"""AoM's own room placement: the engine's `roomInfo_NN` tables in the player's libmcfandroid.so.

    uv run --frozen python tools/aom_engine_rooms.py --selftest     # engine-free

`MapJump` (libmcfandroid.so 003c8824) copies `roomInfo_<map>` (0x910c bytes, one exported symbol
per map M0000-M0031) into ModeGame+0x9d8, and `ModeGame::RoomLocalToWorldX/Z` (003e3584/003e35b8),
`MakeRoomMinMax` (003e61b8) and `IsInsideRoom` (003e7278) place every room from it:

- +0x04 + 16*t: room type t (eight types), float width, depth and two more floats, AoM units.
- +0x84, +0x88: the room grid's width and height (int32).
- +0x8c + 0x88*(x + width*y): room (x, y)'s record, int32 type, int32, then its resource name
  (`sk1/M####_XX_YY`, NUL padded); an empty name is no room.

Room (x, y) of type t spans [x*W_t, (x+1)*W_t) by [y*H_t, (y+1)*H_t) in map units, and room-local
coordinates (EvBox cells, MapJump positions) are relative to (x*W_t, y*H_t). Rooms of one map do not
share a pitch: M0011's 330x270 cave rooms sit at z 0, 270, 540, and M0023 (5,0), a 600x240 arena,
starts at x 3000. The two further type floats (-15 for 330x270 rooms) are not read by placement.
Offline maintainer use; the product never reads AoM data.
"""

from __future__ import annotations

import argparse
import struct
import sys

ENGINE_MEMBER = "lib/arm64-v8a/libmcfandroid.so"
ROOM_INFO_SYMBOL = "roomInfo_{:02d}"
ROOM_INFO_BYTES = 0x910C
TYPE_OFFSET, TYPE_COUNT, TYPE_BYTES = 0x04, 8, 0x10
GRID_OFFSET = 0x84
RECORD_OFFSET, RECORD_BYTES = 0x8C, 0x88
RECORD_NAME_OFFSET = 8
UNITS_PER_CELL = 30.0


class EngineError(ValueError):
    """A reason the engine's room table could not be read."""


class EngineRoom:
    """One room record: grid position, type size in AoM units and resource name."""

    __slots__ = ("x", "y", "type", "width", "depth", "name")

    def __init__(self, x: int, y: int, room_type: int, width: float, depth: float, name: str) -> None:
        self.x, self.y, self.type, self.width, self.depth, self.name = x, y, room_type, width, depth, name

    @property
    def origin(self) -> tuple[float, float]:
        """RoomLocalToWorldX/Z(0): the room's local origin in map units."""
        return self.x * self.width, self.y * self.depth

    @property
    def extent(self) -> tuple[float, float, float, float]:
        """MakeRoomMinMax: (x0, z0, x1, z1) in map units."""
        x0, z0 = self.origin
        return x0, z0, x0 + self.width, z0 + self.depth

    @property
    def cells(self) -> tuple[int, int]:
        """The room's size in cells."""
        return round(self.width / UNITS_PER_CELL), round(self.depth / UNITS_PER_CELL)


def elf_symbols(data: bytes) -> dict[str, int]:
    """{name: file offset} of every defined dynamic symbol of a little-endian ELF64 object."""
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise EngineError("the engine is not a little-endian ELF64 object")
    phoff, shoff = struct.unpack_from("<QQ", data, 0x20)
    phentsize, phnum, shentsize, shnum = struct.unpack_from("<4H", data, 0x36)
    loads = []
    for index in range(phnum):
        kind, _, offset, vaddr, _, filesz = struct.unpack_from("<IIQQQQ", data, phoff + index * phentsize)
        if kind == 1:
            loads.append((vaddr, offset, filesz))
    sections = [struct.unpack_from("<IIQQQQIIQQ", data, shoff + index * shentsize) for index in range(shnum)]
    dynsym = next((s for s in sections if s[1] == 11), None)
    if dynsym is None:
        raise EngineError("the engine has no dynamic symbol table")
    strings = sections[dynsym[6]]
    symbols = {}
    for index in range(dynsym[5] // 24):
        name_offset, _, _, shndx, value, _ = struct.unpack_from("<IBBHQQ", data, dynsym[4] + index * 24)
        if shndx == 0 or name_offset == 0:
            continue
        end = data.index(b"\0", strings[4] + name_offset)
        name = data[strings[4] + name_offset:end].decode("latin-1")
        for vaddr, offset, filesz in loads:
            if vaddr <= value < vaddr + filesz:
                symbols[name] = value - vaddr + offset
                break
    return symbols


def decode_room_info(blob: bytes, aom_map: int) -> list[EngineRoom]:
    """Every named room of one `roomInfo_NN` blob, in record order."""
    if len(blob) != ROOM_INFO_BYTES:
        raise EngineError(f"roomInfo_{aom_map:02d} is {len(blob)} bytes, not {ROOM_INFO_BYTES}")
    types = [struct.unpack_from("<2f", blob, TYPE_OFFSET + t * TYPE_BYTES) for t in range(TYPE_COUNT)]
    width, height = struct.unpack_from("<2i", blob, GRID_OFFSET)
    records = (ROOM_INFO_BYTES - RECORD_OFFSET) // RECORD_BYTES
    if not (0 < width and 0 < height and width * height <= records):
        raise EngineError(f"roomInfo_{aom_map:02d} grid {width}x{height} exceeds its {records} records")
    rooms = []
    for index in range(width * height):
        offset = RECORD_OFFSET + index * RECORD_BYTES
        room_type = struct.unpack_from("<i", blob, offset)[0]
        name = blob[offset + RECORD_NAME_OFFSET:offset + RECORD_BYTES].split(b"\0")[0].decode("latin-1")
        if not name:
            continue
        y, x = divmod(index, width)
        if name != f"sk1/M{aom_map:04d}_{x:02d}_{y:02d}":
            raise EngineError(f"roomInfo_{aom_map:02d} record {index} ({x},{y}) names {name}")
        if not 0 <= room_type < TYPE_COUNT:
            raise EngineError(f"{name} has room type {room_type}")
        type_width, type_depth = types[room_type]
        if type_width <= 0 or type_depth <= 0:
            raise EngineError(f"{name} room type {room_type} has no size")
        rooms.append(EngineRoom(x, y, room_type, type_width, type_depth, name))
    if not rooms:
        raise EngineError(f"roomInfo_{aom_map:02d} names no room")
    return rooms


def map_rooms(engine: bytes, aom_map: int) -> list[EngineRoom]:
    symbol = ROOM_INFO_SYMBOL.format(aom_map)
    offset = elf_symbols(engine).get(symbol)
    if offset is None:
        raise EngineError(f"the engine exports no {symbol}")
    return decode_room_info(engine[offset:offset + ROOM_INFO_BYTES], aom_map)


def synthetic_room_info(aom_map: int, grid: tuple[int, int], types: dict[int, tuple[float, float]],
                        rooms: dict[tuple[int, int], int]) -> bytes:
    """A `roomInfo_NN` blob for selftests: `rooms` maps (x, y) to its type."""
    blob = bytearray(ROOM_INFO_BYTES)
    struct.pack_into("<i", blob, 0, 1)
    for t in range(TYPE_COUNT):
        struct.pack_into("<4f", blob, TYPE_OFFSET + t * TYPE_BYTES, *types.get(t, (300.0, 240.0)), 0.0, 0.0)
    struct.pack_into("<2i", blob, GRID_OFFSET, *grid)
    for (x, y), room_type in rooms.items():
        offset = RECORD_OFFSET + (x + grid[0] * y) * RECORD_BYTES
        struct.pack_into("<2i", blob, offset, room_type, 0)
        name = f"sk1/M{aom_map:04d}_{x:02d}_{y:02d}".encode()
        blob[offset + RECORD_NAME_OFFSET:offset + RECORD_NAME_OFFSET + len(name)] = name
    return bytes(blob)


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    blob = synthetic_room_info(23, (6, 6), {1: (330.0, 270.0), 2: (600.0, 240.0)},
                               {(3, 0): 1, (5, 0): 2, (0, 1): 1})
    rooms = {(room.x, room.y): room for room in decode_room_info(blob, 23)}
    check(sorted(rooms) == [(0, 1), (3, 0), (5, 0)], "only named records are rooms")
    check(rooms[(5, 0)].extent == (3000.0, 0.0, 3600.0, 240.0) and rooms[(5, 0)].cells == (20, 8),
          "a 600x240 room at x 5 spans 3000..3600: its own type's pitch")
    check(rooms[(0, 1)].origin == (0.0, 270.0) and rooms[(0, 1)].cells == (11, 9),
          "a 330x270 room at y 1 starts at z 270")
    broken = bytearray(blob)
    broken[RECORD_OFFSET + 3 * RECORD_BYTES + RECORD_NAME_OFFSET + 10] = ord("9")
    for bad in (bytes(broken), blob[:-1]):
        try:
            decode_room_info(bad, 23)
        except EngineError:
            checks += 1
            continue
        raise AssertionError("a malformed room table decoded")
    print(f"aom engine rooms selftest: {checks}/{checks} checks passed (record names, per-type pitch, refusals)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    parser.error("this module is read by tools/aom_world_import.py; only --selftest runs here")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
