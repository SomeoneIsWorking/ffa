#!/usr/bin/env python3
"""Validate SameBoy's per-scanline PPU capture.

The capture is a binary instrument, not a renderer: every record is the state observed at the
start of one LCD line. This check refuses truncated or incomplete captures and reports how much
scanout it actually inspected, so an empty or LCD-off run cannot look like evidence.
"""

from __future__ import annotations

import argparse
import pathlib
import struct
import sys

MAGIC = b"FFAPPU1\0"
HEADER = struct.Struct("<8sIIQ")
REGISTER_BYTES = 9
RECORD_BYTES = REGISTER_BYTES + 8192 + 160 + 64 + 64
VISIBLE_LINES = set(range(144))


def parse_capture(data: bytes) -> tuple[int, list[tuple[int, bytes, bytes, bytes, bytes]]]:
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
        records.append((registers[0], vram, oam, bg_palettes, obj_palettes))
    return frame, records


def validate_records(records: list[tuple[int, bytes, bytes, bytes, bytes]]) -> str | None:
    if len(records) < 144:
        return f"only {len(records)} scanline record(s); a run must expose at least 144 lines"
    discontinuities = [
        (index - 1, records[index - 1][0], records[index][0])
        for index in range(1, len(records))
        if records[index][0] != (records[index - 1][0] + 1) % 153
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
    lines = {record[0] for record in records}
    missing = sorted(VISIBLE_LINES - lines)
    vram_changes = sum(records[index][1] != records[index - 1][1] for index in range(1, len(records)))
    print(f"PPU capture: frame {frame}, {len(records)} scanline record(s), {len(lines)} distinct line(s), "
          f"{len(VISIBLE_LINES) - len(missing)}/144 visible lines present, {vram_changes} VRAM transition(s)")
    invalid = validate_records(records)
    if invalid:
        print(f"FAIL — {invalid}", file=sys.stderr)
        return 1
    print("OK — capture has a bounded contiguous scanout denominator and per-line backing state")
    return 0


def selftest() -> int:
    def record(line: int, scx: int, vram_byte: int) -> bytes:
        registers = bytes((line, 0x91, 0x00, scx, 0x00, line, 0x07, 0x00, 0xE4))
        vram = bytes((vram_byte,)) + bytes(8191)
        return registers + vram + bytes(160 + 64 + 64)

    records = b"".join(record(line, line & 0xFF, line) for line in range(144))
    valid = HEADER.pack(MAGIC, 1, 144, 7) + records
    failures = []
    try:
        frame, parsed = parse_capture(valid)
        if frame != 7 or len(parsed) != 144 or parsed[1][1] == parsed[0][1]:
            failures.append("valid capture did not preserve frame, denominator, and VRAM transition")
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
    print(f"selftest: header/record bounds, line denominator, and transition discriminator "
          f"({3 - len(failures)}/3 assertions passed)")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=pathlib.Path, nargs="?")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.path is None:
        parser.error("a capture path is required (or --selftest)")
    return check(args.path)


if __name__ == "__main__":
    raise SystemExit(main())
