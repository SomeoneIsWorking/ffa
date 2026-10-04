#!/usr/bin/env python3
"""Predict the DX per-cell CGB palette from the ROM, and check it against what the game drew.

    tools/extract/dx_attrs.py --image scratch/raw/dx-image.gb \
        --vram scratch/raw/vram.bin --wram scratch/raw/wram.bin --scroll 0,0
    tools/extract/dx_attrs.py --selftest

WHY THIS EXISTS. The diorama takes each cell's palette from the LIVE BG tilemap, which is correct
and which is also why rendering a room in colour requires standing in it. The base ROM is DMG-only
and has no CGB attributes at all, so the assignment is added by the DX patch and appears in no
disassembly. This is the reimplementation of it, and the gate that says the reimplementation still
agrees with the game.

THE MECHANISM, reverse engineered from three DX banks (found by watching the address each stage
writes, read with `FFA_BANK=<n> FFA_IMAGE=dx scripts/ghidra-decomp.sh`):

    scene_id   = (roomX << 4) | roomY                                  // the room, in hex
    page       = image[ bank $11 ][ (((map & $7f) + $41) << 8 | scene_id) - $4000 ]   // = [$DC00]
    attr(cell) = image[ bank $12 ][ ((page + $41) << 8 | [$DA00 + tile(cell)]) - $4000 ]
    pal_sel    = image[ bank $11 ][ (((map & $7f) + $61) << 8 | scene_id) - $4000 ]
    palettes   = image[ bank $10 ][ $4100 + block * $40 ]  .. + 64

  where `block` is `pal_sel` unless it is one of two sentinels. `dx_palette` owns that step and
  carries the decompilation; the short version is that a table byte of 0 is NOT block 0 and NOT
  block $1f but block $ea (bank $10:$7f25), and a $7f needs live [$d7d4].

  The last two lines are a SECOND table in the same bank, $2000 after the first and indexed
  identically. It is not the attribute page — they agree on only 228 of the world's 1100 rooms —
  which is how one selector stood in for both until maps $08 and $0e drew a cave and a town in
  another scene's colours (issue #53, claim C058, replacing the falsified C038).

  bank $12 at $4040   writes the attribute map, one byte per cell, toggling VBK around each write
  bank $11 at $4000   fills [$DC00] from a 16-page table — one page per map, indexed by scene id
  bank $13 at $42e0   an MRU list of 64 (map, scene id) pairs at $C400; the FRONT pair is the
                      live one, which is why the page selector is read from $C400/$C401

So a cell's palette is a function of its TILE INDEX alone within a scene, through two indirections:

    $DA00 + tile   a 256-byte WRAM table, tile -> an offset within a page
    [$DC00] + $41  the page, i.e. which of bank $12's tables this scene uses

$DA00 TURNS OUT NOT TO BE NEEDED. It looked like the last live input: bank $13 at $4009 fills it
one entry at a time as tiles are uploaded, `[$DA00 + vram_slot] = class`, indexed by WHERE a tile
landed rather than by which tile it is, and its 256 live bytes appear nowhere in the image. But
the CLASS it stores is the tile's index in the ROM's own metatile table — measured, 320/320 on a
settled scene — so $DA00 is just the loader's record of which source tile went into which slot,
and a caller that already knows the source tile index (the port does: read_metatiles gives it)
can skip the slot entirely and index the page directly.

So --rom-only predicts a room's whole attribute map from (map, roomX, roomY) plus the metatile
grid, with no VRAM and no WRAM tables. 1920/1920 cells over six settled scenes.

THE DENOMINATOR ON THAT: all six are map $00, two rooms, two pages. No settled scene on another
map has been captured yet — a run has to be standing in one, not mid-transition and not in a
menu, and the identity is exactly the thing that fails on an unsettled frame (on a menu frame it
scored 0/320, because the tilemap on screen is not the room's).

AND A WARNING ABOUT THE VRAM WITNESS, learned the hard way here. This file's `compare()` scores the
prediction against VRAM bank 1's attribute map, and on several maps that live map disagrees with
the PICTURE the machine drew — on map $08 (4,4) the live attributes reproduce 218 differing cells
while the ROM-side page reproduces 0, and the same inversion holds on maps $05, $07 and $0e. The
attributes are rewritten after the room is on screen (the HUD/window branch fixes them at 7, and the
window passes $7f), so a VRAM dump taken at the end of a run is not a witness for what was DRAWN.
`check_extraction.py` compares against the screenshot, which is, and on that oracle the derivation
is 0 differing cells outside sprites on all six DX fixtures. Do not add a VRAM-based score here
without noticing this.

WHAT IT STRUCTURALLY CANNOT SEE. Only the 20x16 tiles of the ROOM, taken from the scroll position.
Outside that the window/HUD is drawn by the same routine's other branch, which fixes the attribute
at 7 regardless of tile, so counting those cells would mix two mechanisms and inflate or deflate
the score depending on how much HUD happened to be on screen. The room is the denominator.
"""
from __future__ import annotations

import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import dx_palette  # noqa: E402
from ffa_rom import Rom, read_map_headers, read_metatiles  # noqa: E402

# Re-exported so callers keep importing the tables they have always used. The values are
# dx_palette's; PAL_DEFAULT is the block a table-zero selector actually gets ($ea, bank $10:$7f25).
ATTR_BANK = dx_palette.ATTR_BANK
PAGE_BANK = dx_palette.PAGE_BANK
PAL_BANK = dx_palette.PAL_BANK
PAL_BASE = dx_palette.PAL_BASE
PAGE_BIAS = dx_palette.PAGE_BIAS
PAL_PAGE_BIAS = dx_palette.PAL_PAGE_BIAS
PAL_COMPUTED = dx_palette.PAL_COMPUTED
PAL_DEFAULT = dx_palette.SENTINEL_BLOCK
PAL_COMPUTED_FALLBACK = dx_palette.COMPUTED_FALLBACK_BLOCK

SCENE = 0xC400       # [$C400] map, [$C401] scene id — the front of bank $13's MRU list
DA_TABLE = 0xDA00    # tile -> page offset
DC_SELECT = 0xDC00   # scene -> which page of bank $12
# The PALETTE selector is a SECOND 16x256 table in the same bank, $2000 later — same shape, same
# indexing, its own bias. It is not the attribute page: the two tables agree on only 228 of the
# world's 1100 rooms (issue #53).
#
# Both selectors and both sentinels are owned by dx_palette, which carries the decompilation:
#
#   bank $11:$4000   the selector routine itself:
#       ld a,[$c400] / and $7f / add $41 / ld h,a / ld a,[$c401] / ld l,a / ld a,[hl]
#       ld [$dc00],a          <- the ATTRIBUTE page
#       ld a,h / add $20 / ld h,a / call $4020 / ld [$dc02],a   <- the PALETTE selector
#   `add $20` to the high byte is why the palette table sits at bias $41+$20 = $61.
#
#   bank $10:$4050   selector -> address:
#       cp $00 / ... / ld a,$1f          <- CONDITIONAL on [$c00c] != 0; [$c00c] is entry 3's Y
#       srl a / srl a / add $41 / ld h,a / (add a,a) x6 / ld l,a    byte of wOAMBuffer ($c000-$c09f),
#   i.e. HL = $4100 + sel * $40, which is where PAL_BASE comes from.   so this is live sprite state,
#   NOT a ROM-derivable rule — and it is not the path a table-zero     not a room identity.
#   scene takes: bank $10:$7f00 -> $7f25 `ld a,$ea` -> $4050. See dx_palette.
#
#   bank $11:$4020   the $7f sentinel: cp $7f / ret nz / call $7f00, which indexes a table at
#   bank $11:$7f80 by [$d7d4] plus a per-map base ($80 map $02, $90 map $03, $a0 otherwise, +$30
#   when the scene id is 1). [$d7d4] is LIVE GAME STATE, so those rooms are not derivable from the
#   ROM alone. Only 6 rooms in the world take this path, all on maps $02/$03/$04.
# PAL_DEFAULT / PAL_COMPUTED / PAL_COMPUTED_FALLBACK now come from dx_palette above.
ROOM_W, ROOM_H = 20, 16   # tiles, i.e. 10x8 metatiles


def wram_d000(wram: bytes, addr: int, svbk: int = 1) -> int:
    """A byte from the switchable $D000-$DFFF window.

    GB_DIRECT_ACCESS_RAM hands back all eight banks end to end, so the bank has to be chosen here.
    Bank 1 is the power-on mapping and the one the game uses; passing anything else is for proving
    that the choice matters rather than for normal use."""
    if not 0xD000 <= addr <= 0xDFFF:
        raise ValueError(f"${addr:04x} is not in the switchable window")
    off = svbk * 0x1000 + (addr - 0xD000)
    if off >= len(wram):
        raise ValueError(f"WRAM dump is {len(wram)} bytes, too short for bank {svbk}")
    return wram[off]


def predict(image: bytes, tile: int, da: list[int], select: int):
    """The attribute this tile should be drawn with, or None if the lookup leaves the ROM window."""
    addr = (((select + PAGE_BIAS) & 0xFF) << 8) | da[tile]
    if not 0x4000 <= addr < 0x8000:
        return None
    off = ATTR_BANK * 0x4000 + (addr - 0x4000)
    return image[off] if off < len(image) else None


def page_from_rom(image: bytes, map_id: int, scene_id: int):
    """What [$DC00] should be, straight out of bank $11. None if the lookup leaves the window."""
    addr = ((((map_id & 0x7F) + PAGE_BIAS) & 0xFF) << 8) | scene_id
    if not 0x4000 <= addr < 0x8000:
        return None
    off = PAGE_BANK * 0x4000 + (addr - 0x4000)
    return image[off] if off < len(image) else None


def palette_selector_from_rom(image: bytes, map_id: int, scene_id: int):
    """Which 64-byte block of bank $10 this scene's 8 BG palettes come from. None if out of window.

    MEASURED, not assumed: over the 11 live CGB-palette dumps whose block appears exactly once in
    the image, this returns the true selector 11/11, including the 5 (maps $08 and $0e) where the
    attribute page selector returns the wrong one. It CANNOT distinguish itself from page_from_rom
    on maps $00/$03/$09/$0a/$0b/$0d, where the two tables happen to hold the same value.

    The derivation lives in `dx_palette`, which also owns the two sentinels — a table-zero selector
    is block $ea (bank $10:$7f25 `ld a,$ea`), NOT $1f (bank $10:$405e, conditional on [$c00c], a
    byte of the game's own OAM shadow at $c000-$c09f). 32 of 32 BG colours exact on three
    sentinel rooms for $ea; 4 of 32 for $1f."""
    try:
        block, _how, _guessed = dx_palette.palette_block(image, map_id, scene_id)
    except dx_palette.UnsupportedRoom:
        return None
    return block


def palette_path(image: bytes, map_id: int, scene_id: int) -> str:
    """Which path this scene's palette takes — so a caller can report a guess AS a guess."""
    try:
        _block, how, guessed = dx_palette.palette_block(image, map_id, scene_id)
    except dx_palette.UnsupportedRoom:
        return "out-of-window"
    return how + (" — GUESSED" if guessed else "")


def scene_id_from_room(room_x: int, room_y: int) -> int:
    """The room number as two nibbles. Measured on three scenes across two maps: (10,9) -> $a9,
    (6,5) -> $65, (1,1) -> $11. It also says a map can hold at most 16x16 rooms, which is a
    prediction this will fail on if it is wrong."""
    return ((room_x & 0x0F) << 4) | (room_y & 0x0F)


def attrs_from_rom(image: bytes, base: bytes, map_id: int, room_x: int, room_y: int,
                   grid: list[int]):
    """A room's 10x8x4 attributes from the ROM alone. Returns (attrs, page) or raises.

    `grid` is the room's 80 metatile indices. It comes from the map decoder (re-frontier step
    map-extract), not from here — this function is about COLOUR, and taking the grid as an
    argument keeps a map-decoding bug from being reported as a palette disagreement."""
    header = next((h for h in read_map_headers(Rom(base)) if h.index == map_id), None)
    if header is None:
        raise ValueError(f"no map ${map_id:02x} in the base ROM's headers")
    metatiles = read_metatiles(Rom(base), header)
    page = page_from_rom(image, map_id, scene_id_from_room(room_x, room_y))
    if page is None:
        raise ValueError(f"map ${map_id:02x} room ({room_x},{room_y}) has no page selector")
    out = []
    for cell in grid:
        quad = []
        for tile in metatiles[cell].tiles:
            addr = (((page + PAGE_BIAS) & 0xFF) << 8) | tile
            off = ATTR_BANK * 0x4000 + (addr - 0x4000)
            quad.append(image[off] if 0x4000 <= addr < 0x8000 and off < len(image) else None)
        out.append(quad)
    return out, page


def compare_rom_only(image: bytes, base: bytes, vram: bytes, wram: bytes, scx: int, scy: int):
    """The ROM-only prediction against what the PPU actually holds. (hits, total, page)."""
    map_id, room_x, room_y = wram[0x3F5], wram[0x3F6], wram[0x3F7]
    grid = list(wram[0x350:0x350 + 80])
    quads, page = attrs_from_rom(image, base, map_id, room_x, room_y, grid)
    attrs = vram[0x3800:0x3C00]
    tx0, ty0 = scx // 8, scy // 8
    hits = 0
    for my in range(8):
        for mx in range(10):
            for q, pred in enumerate(quads[my * 10 + mx]):
                cx = (tx0 + mx * 2 + (q % 2)) & 31
                cy = (ty0 + my * 2 + (q // 2)) & 31
                if pred == attrs[cy * 32 + cx]:
                    hits += 1
    return hits, 320, page


def harvest_check(image: bytes, base: bytes, harvest_dirs):
    """Every harvested room-visit that recorded per-cell palettes, ROM prediction vs what was drawn.

    THIS IS THE BROAD ORACLE, and it exists because the settled-scene check has a denominator of
    one map. A harvest line carries the map, the room, the 80 metatiles the game loaded and, on
    CGB, the palette index each cell was DRAWN with — recorded by real runs months apart. Nothing
    here needs a save state or a visit: the prediction is (map, room, metatile) -> palette."""
    from ffa_rom import Rom, read_map_headers, read_metatiles   # noqa: PLC0415
    headers = {h.index: h for h in read_map_headers(Rom(base))}
    cache, rows, hits, total, maps, bad = {}, 0, 0, 0, set(), []
    files = 0
    for d in harvest_dirs:
        for path in sorted(pathlib.Path(d).glob("*.txt")):
            files += 1
            for line in path.read_text().splitlines():
                if not line.strip() or line.startswith("#") or "|" not in line:
                    continue
                body, _, tail = line.partition("|")
                b, t = body.split(), tail.split()
                if len(b) < 83 or len(t) < 80:
                    continue
                try:
                    map_id, rx, ry = (int(v, 16) for v in b[:3])
                    grid = [int(v, 16) for v in b[3:83]]
                    drawn = [int(v) for v in t[:80]]
                except ValueError:
                    continue
                if map_id not in headers:
                    continue
                if map_id not in cache:
                    cache[map_id] = read_metatiles(Rom(base), headers[map_id])
                page = page_from_rom(image, map_id, scene_id_from_room(rx, ry))
                if page is None:
                    continue
                maps.add(map_id)
                rows += 1
                for cell, mti in enumerate(grid):
                    if mti >= len(cache[map_id]):
                        continue
                    addr = (((page + PAGE_BIAS) & 0xFF) << 8) | cache[map_id][mti].tiles[0]
                    pred = image[ATTR_BANK * 0x4000 + (addr - 0x4000)] & 0x07
                    total += 1
                    if pred == drawn[cell]:
                        hits += 1
                    else:
                        bad.append((path.name, map_id, rx, ry, cell % 10, cell // 10, mti,
                                    drawn[cell], pred))
    return hits, total, rows, files, sorted(maps), bad


def palettes_from_rom(image: bytes, selector: int) -> bytes:
    """The scene's 8 BG palettes, 4 colours each, BGR555 little-endian — 64 bytes, ROM only.

    Verified byte-identical to CGB palette RAM on six scenes. The selectors are discriminating
    here in a way they are not for the attribute page: all 32 give DISTINCT blocks, and the two
    seen in play differ in 38 of 64 bytes, so a match is evidence rather than a coincidence."""
    return dx_palette.block_bytes(image, selector)


def compare(image: bytes, vram: bytes, wram: bytes, scx: int, scy: int, svbk: int = 1):
    """Returns (hits, total, misses) over the ROOM's cells only."""
    if len(vram) < 0x4000:
        raise ValueError(f"VRAM dump is {len(vram)} bytes; both banks (16384) are needed — bank 1 "
                         f"holds the attributes and is the whole point")
    tiles, attrs = vram[0x1800:0x1C00], vram[0x3800:0x3C00]
    da = [wram_d000(wram, DA_TABLE + i, svbk) for i in range(256)]
    select = wram_d000(wram, DC_SELECT, svbk)
    # The same number, derived rather than read: bank $11's table for this map, indexed by the
    # scene id at the front of the MRU list. Reported beside the live value so a divergence shows
    # up as a divergence instead of being hidden by using the live one for everything.
    # The scene id from wRoomX/wRoomY rather than from $C401, so the whole chain down to the room
    # coordinates is exercised. If the nibble rule is wrong this diverges instead of agreeing by
    # construction, which reading $C401 would guarantee.
    from_room = scene_id_from_room(wram[0x3F6], wram[0x3F7])
    derived = page_from_rom(image, wram[0x3F5], from_room)
    tx0, ty0 = scx // 8, scy // 8
    hits, misses = 0, []
    for y in range(ROOM_H):
        for x in range(ROOM_W):
            i = ((ty0 + y) & 31) * 32 + ((tx0 + x) & 31)
            got, want = predict(image, tiles[i], da, select), attrs[i]
            if got == want:
                hits += 1
            elif len(misses) < 8:
                misses.append((x, y, tiles[i], want, got))
            else:
                misses.append(None)
    total = ROOM_W * ROOM_H
    return hits, total, [m for m in misses if m], select, derived


def selftest() -> int:
    """Prove the check can say YES and can say NO, on synthetic data with no ROM involved.

    A comparison that only ever agrees is the failure mode here: it would certify the mechanism
    every time, including after the mechanism changed. So the negative case is constructed and
    must be REPORTED as a miss."""
    fails = []
    # A tiny fake image: bank $12's page $46 holds attribute (tile & 7) at offset `tile`.
    image = bytearray(ATTR_BANK * 0x4000 + 0x4000)
    for t in range(256):
        image[ATTR_BANK * 0x4000 + (0x4600 - 0x4000) + t] = t & 7
    vram = bytearray(0x4000)
    wram = bytearray(0x8000)
    for i in range(256):
        wram[0x1000 + (DA_TABLE - 0xD000) + i] = i          # identity tile -> offset
    wram[0x1000 + (DC_SELECT - 0xD000)] = 0x46 - PAGE_BIAS  # select page $46
    for y in range(ROOM_H):
        for x in range(ROOM_W):
            i = y * 32 + x
            tile = (y * ROOM_W + x) & 0xFF
            vram[0x1800 + i] = tile
            vram[0x3800 + i] = tile & 7                      # what the mechanism would draw

    hits, total, misses, _, _ = compare(bytes(image), bytes(vram), bytes(wram), 0, 0)
    if hits != total:
        fails.append(f"POSITIVE case scored {hits}/{total} — the check cannot confirm a scene it "
                     f"was handed agreeing data for")

    # Negative: one cell drawn with the wrong palette must be caught.
    vram[0x3800 + 5 * 32 + 3] ^= 0x04
    hits2, total2, misses2, _, _ = compare(bytes(image), bytes(vram), bytes(wram), 0, 0)
    if hits2 != total2 - 1 or not misses2:
        fails.append(f"NEGATIVE case scored {hits2}/{total2} with {len(misses2)} miss(es) — one "
                     f"corrupted cell was NOT reported, so a disagreeing scene would pass")

    for f in fails:
        print(f"SELFTEST FAIL  {f}", file=sys.stderr)
    print(f"selftest: positive {hits}/{total}, negative {hits2}/{total2} with "
          f"{len(misses2)} reported miss(es) ({2 - len(fails)}/2 assertions passed)")
    return 1 if fails else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--image", help="the DX-patched image (./build/ffa --dx --dump-image ...)")
    ap.add_argument("--vram", help="16 KiB VRAM dump (--dump-vram)")
    ap.add_argument("--wram", help="32 KiB WRAM dump (--dump-wram)")
    ap.add_argument("--scroll", default="0,0", help="SCX,SCY of the frame those dumps came from")
    ap.add_argument("--svbk", type=int, default=1)
    ap.add_argument("--rom-only", action="store_true",
                    help="predict from (map, room, metatile grid) with no VRAM/WRAM tables at all; "
                         "needs --base. ONLY MEANINGFUL ON A SETTLED FRAME — normal play, scroll a "
                         "multiple of 8 — because otherwise the tilemap on screen is not the room")
    ap.add_argument("--base", help="the unpatched base ROM, for the metatile tables")
    ap.add_argument("--palettes", help="raw 64-byte BG palette RAM to check the ROM block against")
    ap.add_argument("--harvest-check", action="store_true",
                    help="check the ROM prediction against every harvested room-visit that recorded "
                         "per-cell palettes. Needs --image and --base. This is the broad oracle: it "
                         "spans every map anyone has walked, without needing a save state in any.")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()

    if args.harvest_check:
        if not args.image or not args.base:
            print("error: --harvest-check needs --image and --base. CHECKED NOTHING.",
                  file=sys.stderr)
            return 2
        dirs = [pathlib.Path(__file__).resolve().parents[2] / "scratch" / "harvest",
                pathlib.Path(__file__).resolve().parents[2] / "tests" / "fixtures"]
        present = [d for d in dirs if d.is_dir()]
        if not present:
            print(f"error: none of {[str(d) for d in dirs]} exists — CHECKED NOTHING. A harvest is "
                  f"produced by `--harvest <path>` on any run.", file=sys.stderr)
            return 2
        hits, total, rows, files, maps, bad = harvest_check(
            pathlib.Path(args.image).read_bytes(), pathlib.Path(args.base).read_bytes(), present)
        if total == 0:
            print(f"error: {files} harvest file(s) held NO room-visit with per-cell palettes — "
                  f"those are only recorded on CGB runs. CHECKED NOTHING.", file=sys.stderr)
            return 2
        print(f"{hits}/{total} cell(s) over {rows} harvested room-visit(s) in {files} file(s), "
              f"maps {' '.join(f'${m:02x}' for m in maps)}")
        if bad:
            print(f"  {len(bad)} disagreement(s):")
            for x in bad[:12]:
                print(f"    {x[0]} map ${x[1]:02x} room ({x[2]},{x[3]}) cell ({x[4]},{x[5]}) "
                      f"metatile ${x[6]:02x}  drawn {x[7]}  predicted {x[8]}")
            return 1
        return 0

    missing = [n for n in ("image", "vram", "wram") if not getattr(args, n)]
    if missing:
        print(f"error: --{' --'.join(missing)} required (or --selftest). COMPARED NOTHING.",
              file=sys.stderr)
        return 2
    for n in ("image", "vram", "wram"):
        if not pathlib.Path(getattr(args, n)).is_file():
            print(f"error: no file at {getattr(args, n)}. COMPARED NOTHING.", file=sys.stderr)
            return 2

    scx, scy = (int(v, 0) for v in args.scroll.split(","))
    if args.rom_only:
        if not args.base:
            print("error: --rom-only needs --base (the metatile tables live in the base ROM). "
                  "COMPARED NOTHING.", file=sys.stderr)
            return 2
        wram = pathlib.Path(args.wram).read_bytes()
        state = wram[0x0A0]
        if state != 0x00 or scx % 8 or scy % 8:
            print(f"refusing: wMainGameState is ${state:02x} and the scroll is ({scx},{scy}). "
                  f"--rom-only compares the ROOM against the tilemap, and on an unsettled frame "
                  f"the tilemap is a transition or a menu — the comparison would score low and "
                  f"say nothing. COMPARED NOTHING.", file=sys.stderr)
            return 2
        hits, total, page = compare_rom_only(pathlib.Path(args.image).read_bytes(),
                                             pathlib.Path(args.base).read_bytes(),
                                             pathlib.Path(args.vram).read_bytes(), wram, scx, scy)
        image_bytes = pathlib.Path(args.image).read_bytes()
        pal_sel = palette_selector_from_rom(image_bytes, wram[0x3F5],
                                            scene_id_from_room(wram[0x3F6], wram[0x3F7]))
        pal = palettes_from_rom(image_bytes, pal_sel or 0)
        live = pathlib.Path(args.palettes).read_bytes()[:64] if args.palettes else None
        pal_note = ""
        if live is not None:
            same = sum(1 for a, b in zip(pal, live) if a == b)
            pal_note = f"; palettes {same}/64 bytes match CGB palette RAM"
        print(f"map ${wram[0x3F5]:02x} room ({wram[0x3F6]},{wram[0x3F7]}) page ${page:02x}: "
              f"{hits}/{total} cells predicted from the ROM ALONE — no VRAM tilemap, no $DA00"
              f"{pal_note}")
        return 0 if hits == total and (live is None or pal == live) else 1
    hits, total, misses, select, derived = compare(pathlib.Path(args.image).read_bytes(),
                                                   pathlib.Path(args.vram).read_bytes(),
                                                   pathlib.Path(args.wram).read_bytes(),
                                                   scx, scy, args.svbk)
    agree = "agrees" if derived == select else f"DISAGREES (rom says ${derived:02x})" \
        if derived is not None else "could not be derived"
    print(f"[$DC00]=${select:02x} -> bank ${ATTR_BANK:02x} page ${(select + PAGE_BIAS) & 0xFF:02x}00; "
          f"bank ${PAGE_BANK:02x}'s page table {agree}; "
          f"{hits}/{total} room cell(s) predicted from the ROM")
    if misses:
        print(f"  {len(misses)} disagreement(s), first few (x, y, tile, drawn, predicted):")
        for m in misses[:8]:
            print(f"    ({m[0]:2},{m[1]:2}) tile ${m[2]:02x}  drawn {m[3]}  predicted {m[4]}")
        return 1
    print("  the ROM reproduces every cell the game drew in this room")
    return 0


if __name__ == "__main__":
    sys.exit(main())
