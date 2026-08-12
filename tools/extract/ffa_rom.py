"""Decoders for Final Fantasy Adventure's ROM data structures.

Every format here was read out of the disassembly, and the citation is on the function that uses it.
Nothing is guessed: where a field is not yet understood it is carried through as `unknown_*` rather
than given a confident name.

The hard rule in this file: a decoder that cannot do its job RAISES. It never returns an empty list
or a zero-filled grid, because "extracted 0 rooms" and "never ran" look identical downstream, and a
plausible-looking empty world is the worst possible output.
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass, field

BASE_ROM_SHA1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8"
# The DX-patched image is a SECOND supported layout, not a relaxation of the check above. Its
# banks $00-$0f carry the same structures at the same addresses, which is why these decoders work
# on it — but it is 1 MiB and it RELOCATES some data into banks the base ROM does not have (map
# $07's room stream lives at bank $18). Naming it explicitly keeps the "confident nonsense" guard
# intact for everything else.
DX_IMAGE_SHA1 = "1ef57a4e566ad2339ed0a66389f838752df9c071"

BANK_SIZE = 0x4000
MAP_COUNT = 16
MAP_HEADER_BANK = 0x08
MAP_HEADER_ADDR = 0x4000
MAP_HEADER_SIZE = 11

ROOM_W = 10
ROOM_H = 8
ROOM_TILES = ROOM_W * ROOM_H
METATILE_SIZE = 6  # four 8x8 tile indices + two bytes of collision/attributes


class RomError(Exception):
    """Raised whenever a decode cannot be completed. Never swallowed inside this module."""


class Rom:
    def __init__(self, data: bytes):
        digest = hashlib.sha1(data).hexdigest()
        if digest == BASE_ROM_SHA1:
            self.is_dx = False
        elif digest == DX_IMAGE_SHA1:
            self.is_dx = True
        else:
            raise RomError(
                f"ROM sha1 {digest} is neither the supported base image ({BASE_ROM_SHA1}) nor the "
                f"DX image ({DX_IMAGE_SHA1}); decoding it with these addresses would produce "
                "confident nonsense"
            )
        self.data = data

    def offset(self, bank: int, addr: int) -> int:
        """Flat file offset for a (bank, address) pair, as symbols are written."""
        if not 0 <= bank < len(self.data) // BANK_SIZE:
            raise RomError(f"bank {bank:#x} is outside this ROM")
        if addr < 0x4000:
            # Bank 0 addresses are absolute; a banked read of them would be wrong.
            return addr
        if addr >= 0x8000:
            raise RomError(f"address {addr:#06x} is not in the ROM window")
        return bank * BANK_SIZE + (addr - 0x4000)

    def u8(self, bank: int, addr: int) -> int:
        return self.data[self.offset(bank, addr)]

    def u16(self, bank: int, addr: int) -> int:
        o = self.offset(bank, addr)
        return self.data[o] | self.data[o + 1] << 8

    def slice(self, bank: int, addr: int, length: int) -> bytes:
        o = self.offset(bank, addr)
        return self.data[o : o + length]


@dataclass
class MapHeader:
    """One of the 16 entries at 08:4000.

    Layout, from the MAP_HEADER macro in src/include/macros.inc:

        dw (gfx) - ($4000 * (BANK(gfx) - $0B))   ; graphics live in bank 0B or 0C, and the bank is
        db unknown_1                             ;   folded in: a value < $4000 means bank 0C
        dw metatiles                             ; same bank as the header (08)
        db metatile_count                        ; $80 outdoor, $6c indoor, $7b caves, $4a title
        db BANK(rooms)
        dw rooms
        db unknown_2
        db unknown_3
    """

    index: int
    gfx_bank: int
    gfx_addr: int
    unknown_1: int
    metatile_addr: int
    metatile_count: int
    room_bank: int
    room_addr: int
    unknown_2: int
    unknown_3: int


def map_arg(text: str) -> int:
    """A --map argument, HEX, the way this project writes map numbers everywhere else.

    ONE parser because there were three, and they disagreed: `int(s, 0)` in dump_room,
    reachability and world_census, `int(s, 16)` in tile_look, free-form strings elsewhere. So
    `--map 14` drew map $0e in one tool and map $14 in another, and `--map 0e` — the form the
    codemap, the issues and `--goto 8:1,4` all use — was an ERROR in half of them. A flag that
    silently means a different map depending on which script you typed it into is a wrong answer,
    not an inconvenience.

    Accepts `0e`, `$0e`, `0x0e`, `e`. Rejects anything out of range rather than letting an
    IndexError surface later as a confusing traceback."""
    t = text.strip().lower()
    if t.startswith("-"):
        raise ValueError(f"--map wants a HEX map number like 0e, $0e or 0x0e; got {text!r}")
    if t.startswith("$"):
        t = t[1:]
    elif t.startswith("0x"):
        t = t[2:]
    try:
        value = int(t, 16)
    except ValueError:
        raise ValueError(f"--map wants a HEX map number like 0e, $0e or 0x0e; got {text!r}") from None
    if not 0 <= value < MAP_COUNT:
        raise ValueError(f"--map {text!r} is map ${value:02x}, but there are only {MAP_COUNT} maps "
                         f"($00-${MAP_COUNT - 1:02x})")
    return value


def read_map_headers(rom: Rom) -> list[MapHeader]:
    headers: list[MapHeader] = []
    for i in range(MAP_COUNT):
        addr = MAP_HEADER_ADDR + i * MAP_HEADER_SIZE
        raw_gfx = rom.u16(MAP_HEADER_BANK, addr)
        # `dw (gfx) - ($4000 * (BANK(gfx) - $0B))`: bank 0B keeps its address ($4000-$7fff), bank 0C
        # has $4000 subtracted and so lands BELOW $4000. Verified against rom.sym — map 00 stores
        # $0000 and tilesetGfxOutdoor is at 0c:4000; map 07 stores $4000 and tilesetGfxTitle is at
        # 0b:4000.
        if raw_gfx < 0x4000:
            gfx_bank, gfx_addr = 0x0C, raw_gfx + 0x4000
        else:
            gfx_bank, gfx_addr = 0x0B, raw_gfx
        headers.append(
            MapHeader(
                index=i,
                gfx_bank=gfx_bank,
                gfx_addr=gfx_addr,
                unknown_1=rom.u8(MAP_HEADER_BANK, addr + 2),
                metatile_addr=rom.u16(MAP_HEADER_BANK, addr + 3),
                metatile_count=rom.u8(MAP_HEADER_BANK, addr + 5),
                room_bank=rom.u8(MAP_HEADER_BANK, addr + 6),
                room_addr=rom.u16(MAP_HEADER_BANK, addr + 7),
                unknown_2=rom.u8(MAP_HEADER_BANK, addr + 9),
                unknown_3=rom.u8(MAP_HEADER_BANK, addr + 10),
            )
        )
    if len(headers) != MAP_COUNT:
        raise RomError(f"decoded {len(headers)} map headers, expected {MAP_COUNT}")
    return headers


@dataclass
class Metatile:
    """Six bytes: four 8x8 tile indices (top-left, top-right, bottom-left, bottom-right) and two
    bytes the disassembly labels 'Collision info?' (src/data/metatiles.asm)."""

    tiles: tuple[int, int, int, int]
    attr_a: int
    attr_b: int

    @property
    def solid(self) -> bool:
        # NOT yet reverse-engineered. Deliberately not exposed as a confident answer — see
        # docs/re-frontier.md, step `metatile-placement`.
        raise NotImplementedError("metatile collision semantics are not reverse-engineered yet")


def read_metatiles(rom: Rom, header: MapHeader) -> list[Metatile]:
    if header.metatile_count == 0:
        raise RomError(f"map {header.index:#04x} declares 0 metatiles")
    out = []
    for i in range(header.metatile_count):
        b = rom.slice(MAP_HEADER_BANK, header.metatile_addr + i * METATILE_SIZE, METATILE_SIZE)
        if len(b) != METATILE_SIZE:
            raise RomError(f"metatile {i} of map {header.index:#04x} runs past the bank")
        out.append(Metatile(tiles=(b[0], b[1], b[2], b[3]), attr_a=b[4], attr_b=b[5]))
    return out


# Template-encoded maps (wMapEncodingType 1) are laid out as:
#
#   +0   db encoding, rle_size, height, width
#   +4   dw template stream        <- ONE shared RLE room layout for the WHOLE map
#   +6   24 bytes: door metatiles, [door type 0..2][door slot 0..3][2 metatiles]
#   +30  room entries, 4 bytes each: dw script, dw room data      (+4+$1a; getRoomPointerTemplatedRoom)
#
# and each room's data is:
#
#   +0   4 door bytes              (loadRoomMetaTilesTemplated's `ld B,$04` loop)
#   +4   (metatile, packedYX) pairs, terminated by a $ff metatile byte. packedYX is decoded by
#        getRoomMetaTilePointerYXinA (bank00:2546), which Ghidra renders as
#        `&wRoomTiles + ((A >> 4) * 10 + (A & 0x0F))` -- i.e. row << 4 | col.
#
# A room is the shared template, with its doors placed and then a handful of cells overwritten.
# Measured against three real rooms harvested from the running game (maps $02, $03, $04): template
# alone 59/80, plus overrides 74/80, plus the door pass 80/80 — exact on all three.
#
# The door pass was only pinned by disassembling bank00:255d. loadRoomMetaTilesTemplated does
# `PUSH DE / PUSH HL ... POP DE / POP HL`, which SWAPS them, so the door-value base ends up as
# (map table pointer + 2) = room_addr+6 — the block that had looked unidentifiable — while HL
# becomes the room data pointer. Reading the C alone left that ambiguous.
TEMPLATE_TABLE_OFFSET = 0x1A
TEMPLATE_DOOR_BYTES = 4
TEMPLATE_DOOR_VALUES = 6      # room_addr + 6: the door metatile table

# doorMetatileLocation (bank00:$221d): 4 entries of 8 bytes, each holding two wRoomTiles pointers
# then the same positions as (x,y). Entry order is south, north, west, east; the door loop indexes
# it with (counter - 1) where counter runs 4..1, so the room's first door byte drives the LAST
# entry. Resolved to cells here so nothing downstream deals in raw WRAM addresses.
DOOR_METATILE_LOCATION = 0x221D
WROOMTILES_ADDR = 0xC350
@dataclass
class MapRooms:
    encoding: int      # 0 = RLE, 1 = template (wMapEncodingType)
    rle_size: int      # run length a $80-flagged byte expands to
    width: int         # in rooms
    height: int
    script_ptrs: list[int] = field(default_factory=list)
    tile_ptrs: list[int] = field(default_factory=list)   # for templates: the ROOM ENTRY pointer


def read_map_rooms(rom: Rom, header: MapHeader) -> MapRooms:
    """The room pointer table: `db encoding, rle_size, width, height` then width*height pairs of
    (script pointer, tile pointer). Seen in src/data/map/00_rooms.asm, where the header is
    `db $00, $03, $10, $10` followed by `DEF RLE_SIZE = 3`."""
    bank, addr = header.room_bank, header.room_addr
    encoding = rom.u8(bank, addr)
    rle_size = rom.u8(bank, addr + 1)
    # HEIGHT comes before WIDTH. loadMap (bank00:272b) stores the third byte to wMapHeight and the
    # fourth to wMapWidth. Both test maps were square, which hid this for a while.
    height = rom.u8(bank, addr + 2)
    width = rom.u8(bank, addr + 3)

    if not 1 <= width <= 32 or not 1 <= height <= 32:
        raise RomError(
            f"map {header.index:#04x} reports a {width}x{height} room grid, which is not credible "
            "— the header layout or bank is wrong"
        )
    if encoding == 0 and not 2 <= rle_size <= 16:
        raise RomError(f"map {header.index:#04x} reports RLE run length {rle_size}")

    rooms = MapRooms(encoding=encoding, rle_size=rle_size, width=width, height=height)
    base = addr + 4
    for i in range(width * height):
        entry = base + i * 4
        rooms.script_ptrs.append(rom.u16(bank, entry))
        rooms.tile_ptrs.append(rom.u16(bank, entry + 2))
    return rooms


def room_tile_stream(rom: Rom, header: MapHeader, rooms: MapRooms, rx: int, ry: int) -> int:
    """Address of the RLE metatile stream for one room.

    RLE maps point at the stream directly. TEMPLATED maps point at a room entry whose first two
    bytes are a pointer to a SHARED stream — several rooms reuse one template — followed by up to
    four door override bytes. From loadRoomMetaTilesTemplated (bank00:255d), which dereferences
    `ld A,[HL+] / ld H,[HL] / ld L,A` before calling loadRoomMetaTilesRLE.
    """
    if not (0 <= rx < rooms.width and 0 <= ry < rooms.height):
        raise RomError(
            f"room ({rx},{ry}) is outside map {header.index:#04x}'s {rooms.width}x{rooms.height} grid"
        )
    if rooms.encoding != 0:
        raise RomError(
            f"map {header.index:#04x} is template-encoded; use decode_template_room()"
        )
    return rooms.tile_ptrs[ry * rooms.width + rx]


def _door_cells(rom: Rom) -> list[tuple[int, int]]:
    """The two wRoomTiles cell indices each door slot writes, read from doorMetatileLocation."""
    out = []
    for slot in range(4):
        base = DOOR_METATILE_LOCATION + slot * 8
        a = rom.data[base] | rom.data[base + 1] << 8
        b = rom.data[base + 2] | rom.data[base + 3] << 8
        out.append((a - WROOMTILES_ADDR, b - WROOMTILES_ADDR))
    return out


def object_reverse_direction(a: int) -> int:
    """bank00:$29e4. A direction BITMASK with each axis flipped: swap bits 0/1, swap bits 2/3."""
    a &= 0x0F
    if a & 0x01 or a & 0x02:
        a ^= 0x03
    if a & 0x04 or a & 0x08:
        a ^= 0x0C
    return a


def decode_template_room(rom: Rom, header: MapHeader, rooms: MapRooms, rx: int, ry: int,
                         entry_dir: int = 0):
    """The full grid for one room of a template-encoded map: shared template, doors, overrides.

    `entry_dir` is the direction bitmask the loader was called with, and it is NOT cosmetic — it
    decides, per door, whether the door-value table is consulted at all.

    bank00:$255d passes A through objectReverseDirection into C, and the door loop does
    `srl C / jr C, .jr_00_25ab`: when the bit shifted out is SET the door is recorded OPEN in
    wDoorStates and the value table is SKIPPED, so the template's own metatiles stand. The two
    callers differ exactly here — $2778 (the loadMap path) passes `ld A,$00`, so no door is open;
    $26b9 (the room-change path) passes `ld A,C`, a live direction, so the door you walked through
    is left open.

    That is the whole of issue #43. Map $04 room (4,0) and map $06 room (3,1) were harvested after
    SCROLLING in, so their south door was open and the game shows the template's $52/$53; a static
    decode with entry_dir=0 applies the value table and gets $42/$43. Both are correct answers to
    different questions, so the direction is a PARAMETER rather than something to fit away.
    Default 0 = the loadMap path, which is what a static extractor is describing."""
    if rooms.encoding == 0:
        raise RomError("decode_template_room called on an RLE map")
    if not (0 <= rx < rooms.width and 0 <= ry < rooms.height):
        raise RomError(f"room ({rx},{ry}) is outside map {header.index:#04x}")

    template_ptr = rom.u16(header.room_bank, header.room_addr + 4)
    grid = decode_room_tiles(rom, header.room_bank, template_ptr, rooms.rle_size)

    entry = header.room_addr + 4 + TEMPLATE_TABLE_OFFSET + (ry * rooms.width + rx) * 4
    room_data = rom.u16(header.room_bank, entry + 2)

    # Doors, before the overrides — an override may legitimately sit on a door cell and must win.
    values = header.room_addr + TEMPLATE_DOOR_VALUES
    cells = _door_cells(rom)
    c = object_reverse_direction(entry_dir)
    for counter in (4, 3, 2, 1):
        slot = 4 - counter
        door = rom.u8(header.room_bank, room_data + slot)
        # $2577: bit 7 set skips to $25a9, which ALSO shifts C — the shift happens on both paths.
        open_bit = c & 1
        c >>= 1
        if door & 0x80:
            continue                     # open: the template's own metatiles stand
        if open_bit:
            continue                     # $257d: this is the side we came from — door left open
        idx = ((door & 0x03) * 4 + slot) * 2
        first = rom.u8(header.room_bank, values + idx)
        second = rom.u8(header.room_bank, values + idx + 1)
        a, b = cells[counter - 1]
        for cell, value in ((a, second), (b, first)):
            if 0 <= cell < ROOM_TILES:
                grid[cell] = value

    ptr = room_data + TEMPLATE_DOOR_BYTES
    for _ in range(ROOM_TILES):          # bounded: a bad pointer stops here, it does not run away
        value = rom.u8(header.room_bank, ptr)
        if value == 0xFF:                # exact terminator, per the decompiled loop (bank00:255d)
            break
        packed = rom.u8(header.room_bank, ptr + 1)
        ptr += 2
        row, col = packed >> 4, packed & 0x0F
        if row >= ROOM_H or col >= ROOM_W:
            break
        grid[row * ROOM_W + col] = value
    return grid


def decode_room_tiles(rom: Rom, bank: int, addr: int, rle_size: int) -> list[int]:
    """Expands one room's 80 metatile indices.

    From the RLE macro (src/include/macros.inc): a byte with bit 7 set expands to `value & $7f`
    repeated RLE_SIZE times; any other byte is a single literal.
    """
    out: list[int] = []
    cursor = addr
    # Bounded so a wrong pointer fails here rather than walking the whole bank.
    while len(out) < ROOM_TILES:
        if cursor >= 0x8000:
            raise RomError(f"room data at {bank:02x}:{addr:04x} ran past the end of the bank")
        b = rom.u8(bank, cursor)
        cursor += 1
        if b & 0x80:
            out.extend([b & 0x7F] * rle_size)
        else:
            out.append(b)
    if len(out) != ROOM_TILES:
        # A run can overshoot the last row; that is normal in the source data, but a decoder that
        # silently truncated would hide a genuine misparse, so it is stated.
        if len(out) > ROOM_TILES:
            out = out[:ROOM_TILES]
        else:
            raise RomError(
                f"room at {bank:02x}:{addr:04x} decoded {len(out)} of {ROOM_TILES} metatiles"
            )
    return out


def decode_tile(rom: Rom, bank: int, addr: int) -> list[int]:
    """One 8x8 2bpp Game Boy tile -> 64 colour indices 0..3."""
    raw = rom.slice(bank, addr, 16)
    if len(raw) != 16:
        raise RomError(f"tile at {bank:02x}:{addr:04x} runs past the bank")
    px = []
    for y in range(8):
        lo, hi = raw[y * 2], raw[y * 2 + 1]
        for x in range(8):
            bit = 7 - x
            px.append(((lo >> bit) & 1) | (((hi >> bit) & 1) << 1))
    return px


# ---------------------------------------------------------------------------- which image to read

DX_CACHE = "data/generated/ffa-dx.gbc"


def dx_hint() -> str:
    return (f"produce it once with:  ./build/ffa --dump-rom {DX_CACHE}\n"
            f"  (that writes the patched bytes from the port's own applier, already verified "
            f"against sha1 {DX_IMAGE_SHA1}; do NOT write a second IPS applier — issue #22)")


def resolve_rom(explicit=None, *, need_dx=True):
    """(Rom, path, note) — DX BY DEFAULT, because DX is what the port targets.

    Every extractor here used to take `--rom` and cheerfully decode whatever it was handed, so
    running one against the base image produced a confident answer about the wrong target. That is
    not a hypothetical: it is a mistake made repeatedly, and the base image genuinely IS the right
    input for one narrow thing (collision analysis, since the patch edits metatile TABLES), which is
    what makes it easy to slip into everywhere else.

    Search order: an explicit path, then $FFA_DX_ROM, then the cached DX image in the repo. The base
    ROM is used only if nothing else is found, and then `note` is a WARNING rather than None — the
    caller must print it. It is not a refusal, because base is legitimate for collision work; it is
    loud, because silence is how this keeps happening.
    """
    import os
    import pathlib

    tried = []
    candidates = []
    if explicit:
        candidates.append(("--rom", pathlib.Path(explicit)))
    else:
        if os.environ.get("FFA_DX_ROM"):
            candidates.append(("env FFA_DX_ROM", pathlib.Path(os.environ["FFA_DX_ROM"])))
        root = pathlib.Path(__file__).resolve().parents[2]
        candidates.append(("cached DX image", root / DX_CACHE))
        if os.environ.get("FFA_ROM"):
            candidates.append(("env FFA_ROM (BASE)", pathlib.Path(os.environ["FFA_ROM"])))

    for origin, path in candidates:
        if not path.is_file():
            tried.append(f"{origin}: {path} — not found")
            continue
        try:
            rom = Rom(path.read_bytes())
        except RomError as exc:
            tried.append(f"{origin}: {path} — {exc}")
            continue
        note = None
        if not rom.is_dx and need_dx:
            note = (f"READ THE BASE IMAGE ({path}), NOT DX. DX is what the port targets and the two "
                    f"do differ — the patch relocates map $07's rooms to bank $18 (issue #47). "
                    f"Results here describe the base game.\n  {dx_hint()}")
        return rom, path, note

    raise RomError("no usable ROM image found. Looked at:\n  " + "\n  ".join(tried) +
                   f"\n{dx_hint()}")
