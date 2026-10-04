#!/usr/bin/env python3
"""The DX colour of one room, derived from the patched image — ONE owner of that derivation.

The DX patch adds CGB attributes and palettes to a DMG game. Banks $10-$13 of the patched image are
that patch: the base-ROM disassembly in `third_party/FFA-Disassembly` does not cover them, so every
address below was read out of the patch's own SM83 (see `tools/extract/dump_room.py` for the same
code in the rasteriser, and `src/app/rom_room_scene.cpp` for the C++ side, which must agree).

    scene_id      = (roomX << 4) | roomY                                    the room, in hex
    attr_selector = image[$11][ (((map & $7f) + $41) << 8 | scene_id) - $4000 ]     -> [$dc00]
    pal_selector  = image[$11][ (((map & $7f) + $61) << 8 | scene_id) - $4000 ]     -> [$dc02]
    block         = $4100 + selector * $40, and the 64 bytes there are the 8 BG palettes

THE TWO TABLES ARE SEPARATE. They agree on 228 of the world's 1100 rooms and disagree on the rest,
so using one number for both colours most of the world from the wrong block (issue #53).

A TABLE-ZERO SELECTOR IS NOT BLOCK 0 — IT IS BLOCK $ea. This is the root cause of issue #51 and it
took three wrong answers to settle, so the whole chain is here rather than in a comment:

  bank $11:$4000  computes both selectors and stores them; `$4020` (`cp $7f / ret nz`) leaves $7f
                  alone and routes it to bank $11:$7f00, which needs live [$d7d4].
  bank $10:$4050  `selector -> $4100 + sel*$40`, expressed by the compiler as
                  H = (sel>>2) + $41, L = (sel&3)<<6. It ALSO holds the only unconditional
                  sentinel, and it is CONDITIONAL on [$c00c]:

      $4050  push af / cp $00 / jr nz,$4064
      $4055  push af / ld a,[$c00c] / cp $00 / jr z,$4063
      $405d  pop af / ld a,$1f / push af / jr $4064
      $4063  pop af

                  [$c00c] IS NOT A FLAG. $c00c is inside `wOAMBuffer`, the game's own 160-byte OAM
                  shadow at $c000-$c09f — $c00c is entry 3's Y+16 byte, live sprite state. So
                  "0 becomes 31" was never a ROM-derivable rule: it is gated on a sprite being on
                  screen. (And it is not the path a table-zero room takes anyway.)

  bank $10:$7f00  the entry point a scene load actually calls, and where a table-zero selector ends
                  up:

      $7f00  push bc/de/hl/af
      $7f04  jr nz,$7f10                     caller's Z flag picks the branch
      $7f06  ldh a,[$45] / cp $30 / jr c,$7f46        (LCDC below $30)
      $7f0c  ld a,$ef / jr $7f25
      $7f10  call $7f30                      A = an LCDC class, or [$dc02]
      $7f13  cp $00 / jr z,$7f25             LCDC >= $40 with [$dc02] == 0
      $7f17  call $7f90 / call $4050         the $7f90 transform below
      $7f25  ld a,$ea
      $7f27  call $4050

                  `$7f25`'s `ld a,$ea` OVERWRITES whatever A was, so both `jr $7f25` sites — and
                  that is every table-zero scene in normal play, where LCDC is $e7 — programme
                  **block $ea**. MEASURED, 32 of 32 BG colours exact on three sentinel rooms
                  (map $09 (4,2), $0b (2,2), $0c (0,3)), where block $1f matches 4 of 32 and block
                  0 matches 1 of 32.

  bank $10:$7f90  the one other table-zero transform, and it needs LIVE state, so it is not this
                  module's answer: `cp $00` on [$dc02], and when it is zero, `A = (BGP ? $f0-$f3
                  class) - 10 : - 6`. Reachable only when LCDC is $10-$3f, i.e. mid-transition.
  bank $10:$7f60  a different entry point again, keyed on wVideoBGP ($c0aa): $e4 routes to $40f0
                  (computed), $3f to block $ee, anything else indexes a table at $7e00. That is the
                  game's DARKNESS system, not room identity, and the room load does not go through it.

WHAT IS NOT DERIVABLE. A $7f selector needs live [$d7d4]; six rooms take it. They get the $7f
table's dominant entry and are reported as a GUESS by `room_colour`, never as a fact.
"""

from __future__ import annotations

import pathlib

ATTR_BANK = 0x12     # attribute byte per tile, one page of 256 per selector
PAGE_BANK = 0x11     # both selector tables: one 256-byte page per map
PAL_BANK = 0x10      # the BG palette blocks, 64 bytes each
PAL_BASE = 0x4100    # block = PAL_BASE + selector * 0x40  (bank $10:$406a/$4074)
PAGE_BIAS = 0x41     # attribute table bias  (bank $11:$4007 `add a,$41`)
PAL_PAGE_BIAS = 0x61  # palette table bias (+ `add $20` on the same high byte, bank $11:$4013)
PAL_COMPUTED = 0x7F  # bank $11:$4021 `cp $7f` — needs live [$d7d4]
SENTINEL_BLOCK = 0xEA  # bank $10:$7f25 `ld a,$ea`, the table-zero scene's block
# The $7f table's own dominant entry. This is the ROM's most common answer for that path, NOT an
# invented colour — but it is still a guess for six rooms, and `room_colour` says so.
COMPUTED_FALLBACK_BLOCK = 0x5E
WINDOW = (0x4000, 0x8000)  # the selectors are read with HL in the switchable window


class UnsupportedRoom(ValueError):
    """A room whose colour the ROM alone cannot supply. Never answered with a made-up colour."""


def scene_id(room_x: int, room_y: int) -> int:
    """The room number as two nibbles. Measured on three scenes across two maps: (10,9) -> $a9,
    (6,5) -> $65, (1,1) -> $11."""
    return ((room_x & 0x0F) << 4) | (room_y & 0x0F)


def selector(image: bytes, map_id: int, scene: int, bias: int) -> int:
    """One of bank $11's two 16x256 tables. Refuses rather than reading outside the window.

    The patch never masks HL back into $4000-$7fff, so a map whose high byte reaches $40 or more
    would make the CPU read echo RAM — WRAM, not the ROM — and no static decode can answer it. No
    shipped map gets near that (16 maps, highest high byte $70); the refusal is here so that a future
    map cannot be coloured from the wrong bytes silently."""
    address = ((((map_id & 0x7F) + bias) & 0xFF) << 8) | scene
    if not WINDOW[0] <= address < WINDOW[1]:
        raise UnsupportedRoom(
            f"map ${map_id:02x} scene ${scene:02x}: selector address ${address:04x} leaves the "
            f"switchable window, so the patch would read echo RAM — not derivable from the ROM")
    return image[PAGE_BANK * 0x4000 + (address - 0x4000)]


def palette_block(image: bytes, map_id: int, scene: int) -> tuple[int, str, bool]:
    """(block, how, guessed) for a scene's 8 BG palettes. `guessed` is True only for the $7f path."""
    raw = selector(image, map_id, scene, PAL_PAGE_BIAS)
    if raw == PAL_COMPUTED:
        return (COMPUTED_FALLBACK_BLOCK,
                f"$7f sentinel (bank $11:$4021) — depends on live [$d7d4]; using the $7f table's "
                f"dominant entry ${COMPUTED_FALLBACK_BLOCK:02x}, which is a GUESS", True)
    if raw == 0:
        return (SENTINEL_BLOCK,
                f"0 sentinel (bank $11:$6a-table entry $00) — the scene load reaches bank $10:$7f25 "
                f"`ld a,$ea`, so the block is ${SENTINEL_BLOCK:02x}, NOT $1f", False)
    return raw, f"table entry ${raw:02x}", False


def block_bytes(image: bytes, block: int) -> bytes:
    """64 bytes: 8 BG palettes x 4 colours, BGR555 little-endian. bank $10:$4100 + block*$40."""
    at = PAL_BANK * 0x4000 + (PAL_BASE + block * 0x40 - 0x4000)
    if at < 0 or at + 64 > len(image):
        raise UnsupportedRoom(
            f"palette block ${block:02x} is at ${at:04x}, outside the ${len(image):x}-byte image — "
            f"the table entry is a block number this image does not contain")
    return image[at:at + 64]


def expand(value: int) -> int:
    """5-bit channel to 8 bits the way SameBoy does it, because that is the picture this is
    checked against (check-extract.sh compares to SameBoy's framebuffer pixel for pixel).

    `(v << 3) | (v >> 2)`, not `v * 255 // 31`, which sits one below SameBoy on most values: on map
    $09 (4,2) that was 2414 of 20480 room pixels off by exactly one in every channel (issue #56)."""
    return (value << 3) | (value >> 2)


def palette_rgb(image: bytes, block: int) -> list[tuple[int, int, int]]:
    """The block's 32 colours as RGB triples, index = palette * 4 + shade."""
    raw = block_bytes(image, block)
    out = []
    for i in range(32):
        word = raw[i * 2] | (raw[i * 2 + 1] << 8)
        out.append(tuple(expand(c) for c in (word & 0x1F, (word >> 5) & 0x1F, (word >> 10) & 0x1F)))
    return out


def attribute_page(image: bytes, map_id: int, scene: int) -> int:
    """[$dc00]: which 256-byte page of bank $12 this scene's per-tile palettes come from."""
    return selector(image, map_id, scene, PAGE_BIAS)


def tile_palette(image: bytes, page: int) -> list[int]:
    """Bank $12's page: one 0-7 palette index per tile index. bank $12:(page + $41)00 + tile."""
    at = ATTR_BANK * 0x4000 + (((page + PAGE_BIAS) & 0xFF) << 8) - 0x4000
    if not 0 <= at or at + 256 > len(image):
        raise UnsupportedRoom(f"attribute page ${page:02x} is outside the image at ${at:04x}")
    return [b & 0x07 for b in image[at:at + 256]]


def room_colour(image: bytes, map_id: int, room_x: int, room_y: int):
    """(palette_rgb, tile_palette, block, attribute_selector, how, guessed) for one room.

    Refuses (UnsupportedRoom) rather than returning a colour it cannot derive. Callers report that
    as a gap; nobody paints a room with an invented palette."""
    scene = scene_id(room_x, room_y)
    block, how, guessed = palette_block(image, map_id, scene)
    page = attribute_page(image, map_id, scene)
    return palette_rgb(image, block), tile_palette(image, page), block, page, how, guessed


def coverage(image: bytes, headers_and_rooms) -> dict:
    """Every room's block across the whole world, from `headers_and_rooms` = [(map, w, h), ...].

    This is the denominator: how much of the world the derivation covers, and how much of it is a
    guess. It reads the real tables, so it moves when the tables do."""
    out = {"rooms": 0, "blocks": {}, "sentinel": 0, "computed": 0, "tables_agree": 0,
           "out_of_window": 0, "unavailable": 0, "per_map": {}}
    for map_id, width, height in headers_and_rooms:
        per_map = out["per_map"].setdefault(map_id, {})
        for ry in range(height):
            for rx in range(width):
                out["rooms"] += 1
                scene = scene_id(rx, ry)
                try:
                    attr = selector(image, map_id, scene, PAGE_BIAS)
                    pal = selector(image, map_id, scene, PAL_PAGE_BIAS)
                except UnsupportedRoom:
                    out["out_of_window"] += 1
                    continue
                if attr == pal:
                    out["tables_agree"] += 1
                if pal == PAL_COMPUTED:
                    out["computed"] += 1
                    block = COMPUTED_FALLBACK_BLOCK
                elif pal == 0:
                    out["sentinel"] += 1
                    block = SENTINEL_BLOCK
                else:
                    block = pal
                if (PAL_BANK * 0x4000 + PAL_BASE + block * 0x40 - 0x4000) + 64 > len(image):
                    out["unavailable"] += 1
                    continue
                out["blocks"][block] = out["blocks"].get(block, 0) + 1
                per_map[block] = per_map.get(block, 0) + 1
    return out


def main() -> int:
    """Prints the world-wide coverage, and every room that cannot be coloured from the ROM."""
    import sys

    import ffa_rom

    if len(sys.argv) < 3:
        print("usage: dx_palette.py <dx-image> <base-rom>", file=sys.stderr)
        return 2
    image = pathlib.Path(sys.argv[1]).read_bytes()
    rom = ffa_rom.Rom(pathlib.Path(sys.argv[2]).read_bytes())
    layout = []
    for header in ffa_rom.read_map_headers(rom):
        rooms = ffa_rom.read_map_rooms(rom, header)
        layout.append((header.index, rooms.width, rooms.height))
    report = coverage(image, layout)
    rooms = report["rooms"]
    guessed = report["computed"]
    covered = rooms - guessed - report["out_of_window"] - report["unavailable"]
    print(f"{rooms} rooms over {len(report['per_map'])} maps; {len(report['blocks'])} distinct "
          f"palette blocks in play")
    print(f"  derived from the ROM alone       : {covered}/{rooms} "
          f"({100 * covered / rooms:.1f}%)")
    print(f"  GUESSED (live [$d7d4] needed)     : {guessed}/{rooms}")
    print(f"  sentinel-0 rooms, block ${SENTINEL_BLOCK:02x}   : {report['sentinel']}/{rooms}")
    print(f"  the two selector tables agree     : {report['tables_agree']}/{rooms} "
          f"({100 * report['tables_agree'] / rooms:.1f}%)")
    print(f"  out of window / block absent      : {report['out_of_window']} / {report['unavailable']}")
    print("  per map (block:rooms):")
    for map_id in sorted(report["per_map"]):
        hist = report["per_map"][map_id]
        total = sum(hist.values())
        print(f"    ${map_id:02x} {total:4}  " + " ".join(f"${b:02x}:{n}" for b, n in sorted(hist.items())))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())