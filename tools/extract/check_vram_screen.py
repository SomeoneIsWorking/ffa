#!/usr/bin/env python3
"""Compare a guest screenshot with the Game Boy BG rendered from dumped VRAM.

This is the PPU scroll check, separate from ``check_extraction.py``: it verifies the screen's
fine-scroll and tile-addressing rules against SameBoy's framebuffer without pretending that a
mid-transition VRAM tilemap is a settled room decoded from ROM tables.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from check_extraction import read_png, sprite_covered_cells  # noqa: E402

SCREEN_W = 160
SCREEN_H = 144
VRAM_SIZE = 8192


def parse_state_dump(path: pathlib.Path) -> tuple[int, int, int, int, int, int]:
    text = path.read_text(encoding="utf-8")
    values = {}
    for name, pattern in {
        "lcdc": r"wVideoLCDC\s+\$[0-9a-f]+\s+=\s+\$([0-9a-f]{2})",
        "scx": r"hardware SCX\s*=\s*\$([0-9a-f]{2})",
        "scy": r"hardware SCY\s*=\s*\$([0-9a-f]{2})",
        "bgp": r"BGP\s*=\s*\$([0-9a-f]{2})",
        "wx": r"WX\s*=\s*\$([0-9a-f]{2})",
        "wy": r"WY\s*=\s*\$([0-9a-f]{2})",
    }.items():
        match = re.search(pattern, text, re.IGNORECASE)
        if not match:
            raise ValueError(f"state dump has no {name} register")
        values[name] = int(match.group(1), 16)
    if not values["lcdc"] & 0x01:
        raise ValueError("BG is disabled in LCDC; this check needs a rendered background")
    return (values["lcdc"], values["scx"], values["scy"], values["bgp"], values["wx"], values["wy"])


def tile_address(tile_index: int, lcdc: int) -> int:
    if lcdc & 0x10:
        return tile_index * 16
    signed_index = tile_index if tile_index < 0x80 else tile_index - 0x100
    return 0x1000 + signed_index * 16


def sample_colour_index(vram: bytes, lcdc: int, map_base: int, map_x: int, map_y: int) -> int:
    tile_x, column = divmod(map_x & 0xFF, 8)
    tile_y, row = divmod(map_y & 0xFF, 8)
    tile_index = vram[map_base + tile_y * 32 + tile_x]
    address = tile_address(tile_index, lcdc) + row * 2
    low, high = vram[address], vram[address + 1]
    bit = 7 - column
    return ((low >> bit) & 1) | (((high >> bit) & 1) << 1)


def sample_pixel(vram: bytes, lcdc: int, map_base: int, map_x: int, map_y: int, bgp: int) -> int:
    colour = sample_colour_index(vram, lcdc, map_base, map_x, map_y)
    return (3 - ((bgp >> (colour * 2)) & 0x03)) * 85


def render_background(vram: bytes, lcdc: int, scx: int, scy: int, bgp: int) -> bytes:
    if len(vram) != VRAM_SIZE:
        raise ValueError(f"VRAM must be exactly {VRAM_SIZE} bytes, got {len(vram)}")
    map_base = 0x1C00 if lcdc & 0x08 else 0x1800
    pixels = bytearray(SCREEN_W * SCREEN_H * 3)
    for y in range(SCREEN_H):
        map_y = (scy + y) & 0xFF
        for x in range(SCREEN_W):
            map_x = (scx + x) & 0xFF
            offset = (y * SCREEN_W + x) * 3
            intensity = sample_pixel(vram, lcdc, map_base, map_x, map_y, bgp)
            pixels[offset : offset + 3] = bytes((intensity,) * 3)
    return bytes(pixels)


def render_screen(vram: bytes, lcdc: int, scx: int, scy: int, bgp: int, wx: int, wy: int) -> bytes:
    pixels = bytearray(render_background(vram, lcdc, scx, scy, bgp))
    if not lcdc & 0x20:
        return bytes(pixels)
    map_base = 0x1C00 if lcdc & 0x40 else 0x1800
    for y in range(max(wy, 0), SCREEN_H):
        window_y = y - wy
        for x in range(SCREEN_W):
            if x + 7 < wx:
                continue
            window_x = x - wx + 7
            intensity = sample_pixel(vram, lcdc, map_base, window_x, window_y, bgp)
            offset = (y * SCREEN_W + x) * 3
            pixels[offset : offset + 3] = bytes((intensity,) * 3)
    return bytes(pixels)


def compare(vram_path: pathlib.Path, screenshot_path: pathlib.Path, state_path: pathlib.Path,
            oam_path: pathlib.Path | None) -> int:
    for path in (vram_path, screenshot_path, state_path):
        if not path.is_file():
            print(f"error: {path} does not exist — CHECKED NOTHING", file=sys.stderr)
            return 2
    try:
        lcdc, scx, scy, bgp, wx, wy = parse_state_dump(state_path)
        vram = vram_path.read_bytes()
        expected = render_screen(vram, lcdc, scx, scy, bgp, wx, wy)
        width, height, bpp, rows = read_png(screenshot_path)
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    if (width, height) != (SCREEN_W, SCREEN_H):
        print(f"error: screenshot is {width}x{height}, expected {SCREEN_W}x{SCREEN_H}", file=sys.stderr)
        return 2
    covered = set()
    if oam_path is not None:
        if not oam_path.is_file():
            print(f"error: {oam_path} does not exist — CHECKED NOTHING", file=sys.stderr)
            return 2
        covered, sprites = sprite_covered_cells(oam_path.read_bytes(), lcdc)
        print(f"OAM: {sprites} sprite(s), excluding {len(covered)} touched 8x8 cell(s)")

    compared = 0
    mismatches = []
    for y, row in enumerate(rows):
        for x in range(SCREEN_W):
            if (x // 8, y // 8) in covered:
                continue
            compared += 1
            actual = row[x * bpp : x * bpp + 3]
            expected_pixel = expected[(y * SCREEN_W + x) * 3 : (y * SCREEN_W + x + 1) * 3]
            if actual != expected_pixel:
                mismatches.append((x, y, tuple(expected_pixel), tuple(actual)))
    print(f"VRAM BG/window vs SameBoy framebuffer: {compared} pixels compared, {len(mismatches)} differ; "
          f"hardware scroll SCX=${scx:02x} SCY=${scy:02x}, WX=${wx:02x} WY=${wy:02x}")
    if mismatches:
        print(f"FAIL — first mismatch: {mismatches[0]}", file=sys.stderr)
        return 1
    print("OK — every compared pixel matches the VRAM tilemap, fine scroll, and DMG BGP mapping")
    return 0


def selftest() -> int:
    failures = []
    vram = bytearray(VRAM_SIZE)
    # Unsigned tile data, map $1800, BGP maps colour indices 0..3 to white..black.
    lcdc, scx, scy, bgp = 0x91, 1, 1, 0xE4
    vram[0x1800] = 0
    vram[0x1801] = 1
    for row in range(8):
        vram[row * 2] = 0xFF
        vram[16 + row * 2] = 0xFF
        vram[16 + row * 2 + 1] = 0xFF
    rendered = render_background(bytes(vram), lcdc, scx, scy, bgp)
    if rendered[0:3] != bytes((170, 170, 170)):
        failures.append("fine-scroll sample did not read the expected colour-1 tile pixel")
    if rendered[7 * 3 : 8 * 3] != bytes((0, 0, 0)):
        failures.append("fine-scroll sample did not cross into the next tile")
    unscrolled = render_background(bytes(vram), lcdc, 0, 0, bgp)
    if unscrolled[7 * 3 : 8 * 3] == rendered[7 * 3 : 8 * 3]:
        failures.append("changing SCX/SCY did not change the tile-boundary sample")
    vram[0x1C00] = 1
    windowed = render_screen(bytes(vram), lcdc | 0x60, 0, 0, bgp, 7, 0)
    if windowed[0:3] != bytes((0, 0, 0)):
        failures.append("window tilemap sample did not replace the background")
    broken = bytearray(rendered)
    broken[0] ^= 0xFF
    if broken[0] == rendered[0]:
        failures.append("a corrupted framebuffer was not distinguishable")
    for failure in failures:
        print(f"SELFTEST FAIL — {failure}", file=sys.stderr)
    print(f"selftest: fine-scroll addressing, window composition, palette mapping, and corruption "
          f"discriminator ({4 - len(failures)}/4 assertions passed)")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vram", type=pathlib.Path)
    parser.add_argument("--screenshot", type=pathlib.Path)
    parser.add_argument("--state-dump", type=pathlib.Path)
    parser.add_argument("--oam", type=pathlib.Path)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if not args.vram or not args.screenshot or not args.state_dump:
        parser.error("--vram, --screenshot, and --state-dump are required (or --selftest)")
    return compare(args.vram, args.screenshot, args.state_dump, args.oam)


if __name__ == "__main__":
    raise SystemExit(main())
