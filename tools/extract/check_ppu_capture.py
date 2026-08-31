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

from check_extraction import read_png, sprite_covered_cells  # noqa: E402
from check_vram_screen import sample_pixel  # noqa: E402

MAGIC = b"FFAPPU1\0"
HEADER = struct.Struct("<8sIIQ")
REGISTER_BYTES = 9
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
    if version != 1:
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
        (index - 1, records[index - 1][0], records[index][0])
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


def render_row(record: PpuLine, y: int) -> bytes:
    pixels = bytearray(160 * 3)
    background_map = 0x1C00 if record.lcdc & 0x08 else 0x1800
    window_map = 0x1C00 if record.lcdc & 0x40 else 0x1800
    for x in range(160):
        window = record.lcdc & 0x20 and y >= record.wy and x + 7 >= record.wx
        if window:
            map_x, map_y, map_base = x - record.wx + 7, y - record.wy, window_map
        else:
            map_x, map_y, map_base = record.scx + x, record.scy + y, background_map
        intensity = sample_pixel(record.vram, record.lcdc, map_base, map_x, map_y, record.bgp)
        pixels[x * 3 : x * 3 + 3] = bytes((intensity,) * 3)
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
        covered, _ = sprite_covered_cells(record.oam, record.lcdc)
        expected = render_row(record, y)
        for x in range(160):
            if (x // 8, y // 8) in covered:
                continue
            compared += 1
            actual = rows[y][x * bpp : x * bpp + 3]
            wanted = expected[x * 3 : x * 3 + 3]
            if actual != wanted:
                mismatches.append((x, y, tuple(wanted), tuple(actual)))
    print(f"PPU scanline BG/window vs SameBoy framebuffer: {compared} pixels compared, "
          f"{len(mismatches)} differ")
    if mismatches:
        print(f"FAIL — first mismatch: {mismatches[0]}", file=sys.stderr)
        return 1
    print("OK — every non-sprite pixel matches its captured scanline state")
    return 0


def selftest() -> int:
    def record(line: int, scx: int, vram_byte: int) -> bytes:
        registers = bytes((line, 0x91, 0x00, scx, 0x00, line, 0x07, 0x00, 0xE4))
        vram = bytearray(8192)
        vram[32] = vram_byte
        vram[0x1801] = 1
        for row in range(8):
            vram[row * 2] = 0xFF
            vram[16 + row * 2] = 0xFF
            vram[16 + row * 2 + 1] = 0xFF
        return registers + bytes(vram) + bytes(160 + 64 + 64)

    records = b"".join(record(line, line & 0xFF, line) for line in range(144))
    valid = HEADER.pack(MAGIC, 1, 144, 7) + records
    failures = []
    try:
        frame, parsed = parse_capture(valid)
        if frame != 7 or len(parsed) != 144 or parsed[1].vram == parsed[0].vram:
            failures.append("valid capture did not preserve frame, denominator, and VRAM transition")
        if render_row(parsed[0], 0) == render_row(dataclasses.replace(parsed[0], scx=8), 0):
            failures.append("scanline renderer did not respond to captured fine scroll")
    except ValueError as error:
        failures.append(f"valid capture rejected: {error}")
    for name, corrupted in (
        ("truncated", valid[:-1]),
        ("wrong magic", b"BADMAGIC" + valid[8:]),
        ("missing line", HEADER.pack(MAGIC, 1, 1, 7) + record(0, 0, 0)),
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
    for failure in failures:
        print(f"SELFTEST FAIL — {failure}", file=sys.stderr)
    print(f"selftest: header/record bounds, line denominator, transition discriminator, and scanline "
          f"rendering ({4 - len(failures)}/4 assertions passed)")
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
