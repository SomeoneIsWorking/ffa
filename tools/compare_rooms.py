#!/usr/bin/env python3
"""Take a picture of every room in the original and in our game, for the scenes of the comparison (plan 0196).

    python3 tools/compare_rooms.py [--map 0F ...] [--missing] [--sheets FOLDER]

The original's rooms are drawn from the user's ROM, ours by the shipping App in a hidden window (tools/story/album.lua). They go to
env-assets/compare/rooms and stay on this machine. --missing takes only those of ours that have no picture yet; --sheets also lays
the pairs out on contact sheets.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT / "tools"), str(ROOT / "tools" / "extract")]
import bootstrap  # noqa: E402
import ffa_rom  # noqa: E402
from capture_scene import hidden_fork  # noqa: E402
from dump_room import ROOM_H, ROOM_W, render_room, write_png  # noqa: E402

FOLDER = ROOT / "env-assets" / "compare" / "rooms"
# Map $07 holds pictures (the title, the overview), not rooms.
PICTURES = 0x07
SHEET_PAIRS = 12

Room = tuple[int, int, int]


def name_of(room: Room) -> str:
    return "%02X-%d-%d" % room


def all_rooms(rom: ffa_rom.Rom) -> list[Room]:
    grids = [(header.index, ffa_rom.read_map_rooms(rom, header)) for header in ffa_rom.read_map_headers(rom)]
    return [(index, x, z) for index, grid in grids if index != PICTURES for z in range(grid.height) for x in range(grid.width)]


def draw_originals(rom: ffa_rom.Rom, rooms: list[Room]) -> None:
    headers = ffa_rom.read_map_headers(rom)
    for room in rooms:
        header = headers[room[0]]
        grid = ffa_rom.read_map_rooms(rom, header)
        try:
            if grid.encoding == 0:
                stream = ffa_rom.room_tile_stream(rom, header, grid, room[1], room[2])
                cells = ffa_rom.decode_room_tiles(rom, header.room_bank, stream, grid.rle_size)
            else:
                cells = ffa_rom.decode_template_room(rom, header, grid, room[1], room[2], 0)
            picture = render_room(rom, header, ffa_rom.read_metatiles(rom, header), cells)
        except ffa_rom.RomError as error:
            print(f"{name_of(room)}: the ROM holds no room there ({error})")
            continue
        write_png(FOLDER / "original" / f"{name_of(room)}.png", picture, ROOM_W * 16, ROOM_H * 16)


def take_ours(rom_path: Path, rooms: list[Room], colour: str) -> int:
    folder = FOLDER / "ours"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "rooms.txt").write_text("".join("%02X %d %d\n" % room for room in rooms))
    command = [str(hidden_fork()), "--hidden", str(ROOT), "--album", str(folder), "--live-rom", str(rom_path), "--live-colour", colour]
    return subprocess.run(command, cwd=ROOT, check=False).returncode


def lay_out(rooms: list[Room], folder: Path) -> None:
    """Pairs, the original left and ours right, three pairs to a line."""
    folder.mkdir(parents=True, exist_ok=True)
    pairs = [room for room in rooms if all((FOLDER / side / f"{name_of(room)}.png").exists() for side in ("original", "ours"))]
    for first in range(0, len(pairs), SHEET_PAIRS):
        shown, command, graph = pairs[first:first + SHEET_PAIRS], ["ffmpeg", "-v", "error", "-y"], []
        for index, room in enumerate(shown):
            for side in ("original", "ours"):
                command += ["-i", str(FOLDER / side / f"{name_of(room)}.png")]
            graph.append(f"[{index * 2}:v]scale=300:240:flags=neighbor[a{index}];[{index * 2 + 1}:v]scale=300:240:flags=area[b{index}];"
                         f"[a{index}][b{index}]hstack,pad=608:262:0:22:color=black,"
                         f"drawtext=text='{name_of(room)}':x=4:y=3:fontsize=16:fontcolor=white,format=rgb24[p{index}]")
        layout = "|".join(f"{index % 3 * 608}_{index // 3 * 262}" for index in range(len(shown)))
        joined = "".join(f"[p{index}]" for index in range(len(shown)))
        graph.append(f"{joined}xstack=inputs={len(shown)}:layout={layout}:fill=black[out]" if len(shown) > 1 else "[p0]null[out]")
        command += ["-filter_complex", ";".join(graph), "-map", "[out]", "-frames:v", "1", "-update", "1",
                    str(folder / f"{first // SHEET_PAIRS + 1:03d}.png")]
        subprocess.run(command, check=True)
    print(f"{len(pairs)} pairs on {-(-len(pairs) // SHEET_PAIRS)} sheets")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--map", type=lambda text: int(text, 16), nargs="*", help="only these maps, in hex")
    parser.add_argument("--missing", action="store_true")
    parser.add_argument("--no-ours", action="store_true", help="leave our game's pictures as they are")
    parser.add_argument("--sheets", type=Path)
    parser.add_argument("--colour", choices=("gb", "colour"), default="colour")
    args = parser.parse_args()
    rom_path = bootstrap.discover_rom(None, ROOT)
    if rom_path is None:
        print("error: no FFA ROM; set FFA_ROM", file=sys.stderr)
        return 2
    rom = ffa_rom.Rom(Path(rom_path).read_bytes())
    rooms = [room for room in all_rooms(rom) if not args.map or room[0] in args.map]
    draw_originals(rom, rooms)
    wanted = [room for room in rooms if not (args.missing and (FOLDER / "ours" / f"{name_of(room)}.png").exists())]
    failed = 0 if args.no_ours or not wanted else take_ours(Path(rom_path), wanted, args.colour)
    if args.sheets:
        lay_out(rooms, args.sheets)
    return failed


if __name__ == "__main__":
    raise SystemExit(main())
