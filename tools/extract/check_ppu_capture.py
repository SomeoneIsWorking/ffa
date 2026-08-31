#!/usr/bin/env python3
"""Validate and replay SameBoy's per-scanline PPU capture.

Every record is the state observed at the start of one LCD line. The checker refuses truncated or
incomplete captures, reports how much scanout it inspected, and can replay the captured BG/window
state against SameBoy's framebuffer.
"""

from __future__ import annotations

import argparse
import dataclasses
import pathlib
import struct
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from check_extraction import read_png  # noqa: E402
from check_vram_screen import sample_colour_index  # noqa: E402

MAGIC = b"FFAPPU1\0"
HEADER = struct.Struct("<8sIIQ")
VERSION = 2
REGISTER_BYTES = 11
RECORD_BYTES = REGISTER_BYTES + 8192 + 160 + 64 + 64
VISIBLE_LINES = set(range(144))


@dataclasses.dataclass(frozen=True)
class PpuLine:
    line: int
    lcdc: int
    stat: int
    scx: int
    scy: int
    ly: int
    wx: int
    wy: int
    bgp: int
    obp0: int
    obp1: int
    vram: bytes
    oam: bytes
    bg_palettes: bytes
    obj_palettes: bytes


def parse_capture(data: bytes) -> tuple[int, list[PpuLine]]:
    if len(data) < HEADER.size:
        raise ValueError(f"capture is {len(data)} bytes, shorter than {HEADER.size}-byte header")
    magic, version, count, frame = HEADER.unpack_from(data)
    if magic != MAGIC:
        raise ValueError(f"unexpected capture magic {magic!r}")
    if version != VERSION:
        raise ValueError(f"unsupported capture version {version}")
    expected = HEADER.size + count * RECORD_BYTES
    if len(data) != expected:
        raise ValueError(f"capture declares {count} record(s) ({expected} bytes), got {len(data)}")
    records = []
    offset = HEADER.size
    for _ in range(count):
        registers = data[offset : offset + REGISTER_BYTES]
        offset += REGISTER_BYTES
        vram = data[offset : offset + 8192]
        offset += 8192
        oam = data[offset : offset + 160]
        offset += 160
        bg_palettes = data[offset : offset + 64]
        offset += 64
        obj_palettes = data[offset : offset + 64]
        offset += 64
        if registers[0] > 152:
            raise ValueError(f"scanline {registers[0]} is outside the LCD 0..152 range")
        records.append(PpuLine(*registers, vram, oam, bg_palettes, obj_palettes))
    return frame, records


def validate_records(records: list[PpuLine]) -> str | None:
    if len(records) < 144:
        return f"only {len(records)} scanline record(s); a run must expose at least 144 lines"
    discontinuities = [
        (index - 1, records[index - 1].line, records[index].line)
        for index in range(1, len(records))
        if records[index].line != (records[index - 1].line + 1) % 153
    ]
    if discontinuities:
        return f"scanline sequence is not contiguous at record {discontinuities[0][0]}"
    return None


def check(path: pathlib.Path) -> int:
    if not path.is_file():
        print(f"error: {path} does not exist — CHECKED NOTHING", file=sys.stderr)
        return 2
    try:
        frame, records = parse_capture(path.read_bytes())
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    lines = {record.line for record in records}
    missing = sorted(VISIBLE_LINES - lines)
    vram_changes = sum(records[index].vram != records[index - 1].vram for index in range(1, len(records)))
    print(f"PPU capture: frame {frame}, {len(records)} scanline record(s), {len(lines)} distinct line(s), "
          f"{len(VISIBLE_LINES) - len(missing)}/144 visible lines present, {vram_changes} VRAM transition(s)")
    invalid = validate_records(records)
    if invalid:
        print(f"FAIL — {invalid}", file=sys.stderr)
        return 1
    print("OK — capture has a bounded contiguous scanout denominator and per-line backing state")
    return 0


def background_row(record: PpuLine, y: int) -> tuple[bytearray, list[int]]:
    pixels = bytearray(160 * 3)
    colours = []
    background_map = 0x1C00 if record.lcdc & 0x08 else 0x1800
    window_map = 0x1C00 if record.lcdc & 0x40 else 0x1800
    for x in range(160):
        window = record.lcdc & 0x20 and y >= record.wy and x + 7 >= record.wx
        if window:
            map_x, map_y, map_base = x - record.wx + 7, y - record.wy, window_map
        else:
            map_x, map_y, map_base = record.scx + x, record.scy + y, background_map
        colour = sample_colour_index(record.vram, record.lcdc, map_base, map_x, map_y)
        colours.append(colour)
        intensity = (3 - ((record.bgp >> (colour * 2)) & 0x03)) * 85
        pixels[x * 3 : x * 3 + 3] = bytes((intensity,) * 3)
    return pixels, colours


def sprite_colour(record: PpuLine, sprite: tuple[int, int, int, int], x: int, y: int) -> int | None:
    sy, sx, tile, attr = sprite
    height = 16 if record.lcdc & 0x04 else 8
    row = y - sy
    column = x - sx
    if attr & 0x40:
        row = height - 1 - row
    if attr & 0x20:
        column = 7 - column
    if height == 16:
        tile &= 0xFE
        if row >= 8:
            tile += 1
            row -= 8
    address = tile * 16 + row * 2
    bit = 7 - column
    low, high = record.vram[address], record.vram[address + 1]
    colour = ((low >> bit) & 1) | (((high >> bit) & 1) << 1)
    if colour == 0:
        return None
    palette = record.obp1 if attr & 0x10 else record.obp0
    return (3 - ((palette >> (colour * 2)) & 0x03)) * 85


def sprites_on_line(record: PpuLine, y: int) -> list[tuple[int, int, int, int]]:
    height = 16 if record.lcdc & 0x04 else 8
    selected = []
    for index in range(40):
        sy_raw, sx_raw, tile, attr = record.oam[index * 4 : index * 4 + 4]
        if sy_raw == 0 or sy_raw >= 160 or sx_raw == 0 or sx_raw >= 168:
            continue
        sy, sx = sy_raw - 16, sx_raw - 8
        if sy <= y < sy + height:
            selected.append((sy, sx, tile, attr, index))
            if len(selected) == 10:
                break
    return [sprite[:4] for sprite in sorted(selected, key=lambda item: (item[1], item[4]))]


def render_row(record: PpuLine, y: int) -> bytes:
    pixels, background_colours = background_row(record, y)
    if not record.lcdc & 0x02:
        return bytes(pixels)
    sprites = sprites_on_line(record, y)
    for x in range(160):
        for sprite in sprites:
            sy, sx, _, attr = sprite
            if not sx <= x < sx + 8:
                continue
            colour = sprite_colour(record, sprite, x, y)
            if colour is None:
                continue
            if attr & 0x80 and background_colours[x] != 0:
                break
            pixels[x * 3 : x * 3 + 3] = bytes((colour,) * 3)
            break
    return bytes(pixels)


def compare_screenshot(records: list[PpuLine], screenshot: pathlib.Path) -> int:
    try:
        width, height, bpp, rows = read_png(screenshot)
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    if (width, height) != (160, 144):
        print(f"error: screenshot is {width}x{height}, expected 160x144", file=sys.stderr)
        return 2
    by_line = {record.line: record for record in records if record.line < 144}
    missing = sorted(VISIBLE_LINES - by_line.keys())
    if missing:
        print(f"error: screenshot comparison has no PPU record for visible line(s) {missing[:8]}; "
              "CHECKED NOTHING", file=sys.stderr)
        return 2
    compared = 0
    mismatches = []
    for y in range(144):
        record = by_line[y]
        expected = render_row(record, y)
        for x in range(160):
            compared += 1
            actual = rows[y][x * bpp : x * bpp + 3]
            wanted = expected[x * 3 : x * 3 + 3]
            if actual != wanted:
                mismatches.append((x, y, tuple(wanted), tuple(actual)))
    print(f"PPU scanline BG/window/sprite vs SameBoy framebuffer: {compared} pixels compared, "
          f"{len(mismatches)} differ")
    if mismatches:
        print(f"FAIL — first mismatch: {mismatches[0]}", file=sys.stderr)
        return 1
    print("OK — every captured pixel matches its scanline state and DMG sprite compositor")
    return 0


def selftest() -> int:
    def record(line: int, scx: int, vram_byte: int) -> bytes:
        registers = bytes((line, 0x91, 0x00, scx, 0x00, line, 0x07, 0x00, 0xE4, 0xE4, 0xE4))
        vram = bytearray(8192)
        vram[32] = vram_byte
        vram[0x1801] = 1
        for row in range(8):
            vram[row * 2] = 0xFF
            vram[16 + row * 2] = 0xFF
            vram[16 + row * 2 + 1] = 0xFF
        return registers + bytes(vram) + bytes(160 + 64 + 64)

    records = b"".join(record(line, line & 0xFF, line) for line in range(144))
    valid = HEADER.pack(MAGIC, VERSION, 144, 7) + records
    failures = []
    valid_parsed: list[PpuLine] = []
    try:
        frame, valid_parsed = parse_capture(valid)
        if frame != 7 or len(valid_parsed) != 144 or valid_parsed[1].vram == valid_parsed[0].vram:
            failures.append("valid capture did not preserve frame, denominator, and VRAM transition")
        if render_row(valid_parsed[0], 0) == render_row(dataclasses.replace(valid_parsed[0], scx=8), 0):
            failures.append("scanline renderer did not respond to captured fine scroll")
    except ValueError as error:
        failures.append(f"valid capture rejected: {error}")
    for name, corrupted in (
        ("truncated", valid[:-1]),
        ("wrong magic", b"BADMAGIC" + valid[8:]),
        ("wrong version", HEADER.pack(MAGIC, VERSION + 1, 144, 7) + records),
        ("missing line", HEADER.pack(MAGIC, VERSION, 1, 7) + record(0, 0, 0)),
    ):
        try:
            frame, parsed = parse_capture(corrupted)
            if name == "missing line":
                if validate_records(parsed) is None:
                    failures.append(f"{name} corruption was accepted")
            else:
                failures.append(f"{name} corruption was accepted")
        except ValueError:
            pass
    if valid_parsed:
        broken_sequence = list(valid_parsed)
        broken_sequence[20] = dataclasses.replace(broken_sequence[20], line=99)
        if validate_records(broken_sequence) is None:
            failures.append("a non-contiguous scanline sequence was accepted")
        sprite_vram = bytearray(len(valid_parsed[0].vram))
        for row in range(8):
            sprite_vram[16 + row * 2] = 0xFF
        sprite_oam = bytes((16, 16, 1, 0)) + bytes(156)
        sprite_record = dataclasses.replace(
            valid_parsed[0], lcdc=0x93, vram=bytes(sprite_vram), oam=sprite_oam, obp0=0xE4
        )
        sprite_row = render_row(sprite_record, 0)
        if sprite_row[8 * 3 : 9 * 3] != bytes((170, 170, 170)):
            failures.append("sprite tile colour was not composited through OBP0")
        priority_vram = bytearray(sprite_vram)
        priority_vram[0] = 0xFF
        priority_record = dataclasses.replace(
            sprite_record, vram=bytes(priority_vram), oam=bytes((16, 16, 1, 0x80)) + bytes(156)
        )
        if render_row(priority_record, 0)[8 * 3 : 9 * 3] != bytes((170, 170, 170)):
            failures.append("a behind-background sprite did not yield to a nonzero BG pixel")
        transparent_vram = bytearray(sprite_vram)
        transparent_vram[16] = 0
        transparent_record = dataclasses.replace(sprite_record, vram=bytes(transparent_vram))
        if render_row(transparent_record, 0)[8 * 3 : 9 * 3] != bytes((255, 255, 255)):
            failures.append("a colour-zero sprite pixel was not transparent")
    for failure in failures:
        print(f"SELFTEST FAIL — {failure}", file=sys.stderr)
    print(f"selftest: header/record bounds, line denominator, transition discriminator, and scanline "
          f"rendering and sprite composition ({10 - len(failures)}/10 assertions passed)")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=pathlib.Path, nargs="?")
    parser.add_argument("--screenshot", type=pathlib.Path)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.path is None:
        parser.error("a capture path is required (or --selftest)")
    result = check(args.path)
    if result or args.screenshot is None:
        return result
    try:
        _, records = parse_capture(args.path.read_bytes())
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    return compare_screenshot(records, args.screenshot)


if __name__ == "__main__":
    raise SystemExit(main())
