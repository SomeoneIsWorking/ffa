"""LAN editor for which FFA map cells are vertical faces (cliff walls) rather than ground.

    uv run --frozen python tools/face_editor.py            # serves http://<this host>:8765/
    uv run --frozen python tools/face_editor.py --port 9000
    uv run --frozen python tools/face_editor.py --area 00:6-8,3-5   # only those rooms of map $00

The page shows a map's FFA rooms; clicking or dragging over cells marks them vertical, or marks one
corner triangle of a cell vertical (an angled tile), and shift-click marks every cell of the map
showing the same picture. A side pane previews the terrain the marks make in 3D. Each change is
written to data/diorama/faces/<map>.faces, the hand-authored record of which cells are walls:
`face X Z` for a whole cell, `face X Z nw|ne|sw|se` for the corner triangle that is wall.
"""

from __future__ import annotations

import argparse
import functools
import http.server
import json
import os
import pathlib
import re
import sys
import threading

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools" / "extract"))

from contact_sheet import room_grid                                     # noqa: E402
from dump_room import png_bytes, render_room                            # noqa: E402
from ffa_rom import MAP_COUNT, Rom, read_map_headers, read_map_rooms, read_metatiles  # noqa: E402

FACES_DIR = ROOT / "data/diorama/faces"
PAGE = ROOT / "tools/face_editor.html"
ROOM_W, ROOM_H = 10, 8
PICTURE_W, PICTURE_H = 160, 128
HEADER = ("# Hand-authored vertical faces of FFA map ${map:02x}: `face X Z` for a map cell that is a wall (cliff)\n"
          "# rather than ground, `face X Z nw|ne|sw|se` for the corner triangle of the cell that is wall.\n"
          "# Written by tools/face_editor.py.\n")
FACE_LINE = re.compile(r"^face (\d+) (\d+)(?: (nw|ne|sw|se))?$")
WHOLE = "v"
KINDS = {WHOLE, "nw", "ne", "sw", "se"}


def load_rom(explicit: str | None) -> Rom:
    path = pathlib.Path(explicit or os.environ.get("FFA_ROM") or ROOT / "third_party/FFA-Disassembly/rom.gb")
    if not path.is_file():
        raise SystemExit(f"no FFA ROM at {path}; pass --rom or set FFA_ROM")
    return Rom(path.read_bytes())


class FaceFile:
    """One map's marked cells on disk."""

    def __init__(self, map_index: int) -> None:
        self.path = FACES_DIR / f"{map_index:02x}.faces"
        self.map_index = map_index

    def read(self) -> list[tuple[int, int, str]]:
        if not self.path.exists():
            return []
        cells = []
        for number, line in enumerate(self.path.read_text(encoding="utf-8").splitlines(), 1):
            if not line or line.startswith("#"):
                continue
            match = FACE_LINE.match(line)
            if not match:
                raise ValueError(f"{self.path.name}:{number} is not `face X Z [corner]`: {line!r}")
            cells.append((int(match[1]), int(match[2]), match[3] or WHOLE))
        return cells

    def write(self, cells: dict[tuple[int, int], str]) -> None:
        lines = [f"face {x} {z}" + ("" if kind == WHOLE else f" {kind}")
                 for (x, z), kind in sorted(cells.items(), key=lambda item: (item[0][1], item[0][0]))]
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.path.with_suffix(".faces.tmp")
        temporary.write_text(HEADER.format(map=self.map_index) + "\n".join(lines) + "\n", encoding="utf-8")
        temporary.replace(self.path)


class MapSource:
    """FFA map art and metatile ids read from the ROM, cached per room."""

    def __init__(self, rom) -> None:
        self.rom = rom
        self.headers = read_map_headers(rom)
        self.lock = threading.Lock()

    @functools.lru_cache(maxsize=None)
    def grid(self, map_index: int) -> tuple[int, int]:
        rooms = read_map_rooms(self.rom, self.headers[map_index])
        return rooms.width, rooms.height

    @functools.lru_cache(maxsize=None)
    def _room(self, map_index: int, room_x: int, room_y: int) -> tuple[list[int], bytes] | None:
        header = self.headers[map_index]
        try:
            tiles = room_grid(self.rom, header, read_map_rooms(self.rom, header), room_x, room_y)
            rows = render_room(self.rom, header, read_metatiles(self.rom, header), tiles)
        except Exception:  # noqa: BLE001 - an unused room has no decodable art; the page shows it blank
            return None
        return tiles, png_bytes(rows, PICTURE_W, PICTURE_H)

    def room(self, map_index: int, room_x: int, room_y: int):
        with self.lock:
            return self._room(map_index, room_x, room_y)

    def tiles(self, map_index: int) -> list[list[int]]:
        """The map's metatile id per cell, -1 in rooms without art."""
        width, height = self.grid(map_index)
        cells = [[-1] * (width * ROOM_W) for _ in range(height * ROOM_H)]
        for room_y in range(height):
            for room_x in range(width):
                room = self.room(map_index, room_x, room_y)
                if room is None:
                    continue
                for index, tile in enumerate(room[0]):
                    cells[room_y * ROOM_H + index // ROOM_W][room_x * ROOM_W + index % ROOM_W] = tile
        return cells


class Area:
    """The rooms the page offers: one map's room rectangle, or every map whole."""

    PATTERN = re.compile(r"^([0-9a-fA-F]{1,2}):(\d+)-(\d+),(\d+)-(\d+)$")

    def __init__(self, text: str | None) -> None:
        self.map_index = None
        if text is None:
            return
        match = self.PATTERN.match(text)
        if not match:
            raise ValueError(f"--area is MAP:RX0-RX1,RY0-RY1, not {text!r}")
        self.map_index = int(match[1], 16)
        self.rooms = tuple(int(value) for value in match.groups()[1:])

    def describe(self, map_index: int, width: int, height: int) -> dict | None:
        entry = {"map": f"{map_index:02x}", "width": width, "height": height}
        if self.map_index is None:
            return entry
        if map_index != self.map_index:
            return None
        rx0, rx1, ry0, ry1 = self.rooms
        if not (0 <= rx0 <= rx1 < width and 0 <= ry0 <= ry1 < height):
            raise ValueError(f"--area rooms lie outside map ${map_index:02x} ({width}x{height} rooms)")
        entry["area"] = {"rx0": rx0, "rx1": rx1, "ry0": ry0, "ry1": ry1}
        return entry


class Handler(http.server.BaseHTTPRequestHandler):
    source: MapSource
    area: Area

    def log_message(self, format, *args):  # noqa: A002 - the base class's name
        return

    def _send(self, status: int, body: bytes, kind: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store" if kind.startswith(("application/json", "text/html"))
                         else "max-age=3600")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, value, status: int = 200) -> None:
        self._send(status, json.dumps(value).encode(), "application/json")

    def _map_index(self, text: str) -> int:
        value = int(text, 16)
        if not 0 <= value < MAP_COUNT:
            raise ValueError(f"no map {text}")
        return value

    def do_GET(self) -> None:  # noqa: N802 - http.server's name
        parts = [part for part in self.path.split("?")[0].split("/") if part]
        try:
            if not parts:
                self._send(200, PAGE.read_bytes(), "text/html; charset=utf-8")
            elif parts == ["api", "maps"]:
                maps = []
                for index in range(MAP_COUNT):
                    try:
                        width, height = self.source.grid(index)
                    except Exception:  # noqa: BLE001 - a map without a credible room table is not offered
                        continue
                    entry = self.area.describe(index, width, height)
                    if entry:
                        maps.append(entry)
                self._json(maps)
            elif len(parts) == 3 and parts[:2] == ["api", "tiles"]:
                self._json(self.source.tiles(self._map_index(parts[2])))
            elif len(parts) == 3 and parts[:2] == ["api", "faces"]:
                self._json(FaceFile(self._map_index(parts[2])).read())
            elif len(parts) == 4 and parts[0] == "room":
                room = self.source.room(self._map_index(parts[1]), int(parts[2]), int(parts[3].removesuffix(".png")))
                if room is None:
                    self._send(404, b"", "text/plain")
                else:
                    self._send(200, room[1], "image/png")
            else:
                self._send(404, b"not found", "text/plain")
        except (ValueError, IndexError) as error:
            self._json({"error": str(error)}, 400)

    def do_POST(self) -> None:  # noqa: N802 - http.server's name
        parts = [part for part in self.path.split("/") if part]
        try:
            if len(parts) != 3 or parts[:2] != ["api", "faces"]:
                self._send(404, b"not found", "text/plain")
                return
            map_index = self._map_index(parts[2])
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
            width, height = self.source.grid(map_index)
            cells = {}
            for x, z, kind in body:
                if kind not in KINDS:
                    raise ValueError(f"unknown face kind {kind!r}")
                if not (0 <= int(x) < width * ROOM_W and 0 <= int(z) < height * ROOM_H):
                    raise ValueError("a cell lies outside the map")
                cells[(int(x), int(z))] = kind
            FaceFile(map_index).write(cells)
            self._json({"saved": len(cells)})
        except (ValueError, TypeError, json.JSONDecodeError) as error:
            self._json({"error": str(error)}, 400)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--host", default="0.0.0.0", help="address to listen on (default: every interface)")
    parser.add_argument("--rom", help="FFA ROM (default: $FFA_ROM or third_party/FFA-Disassembly/rom.gb)")
    parser.add_argument("--area", help="only these rooms, MAP:RX0-RX1,RY0-RY1 (e.g. 00:6-8,3-5)")
    args = parser.parse_args()
    Handler.source = MapSource(load_rom(args.rom))
    Handler.area = Area(args.area)
    server = http.server.ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"face editor on http://{args.host}:{args.port}/", flush=True)
    server.serve_forever()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
