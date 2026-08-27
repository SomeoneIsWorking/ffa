#!/usr/bin/env python3
"""Render a coordinate-locked FFA/AoM overworld correspondence atlas.

The only established cross-game registration is FFA map $00 room ``(x,y)`` to AoM room state
``M0000_xx_yy``.  This tool makes that denominator explicit.  It clips every AoM room-state mesh
to the map cell that owns it before selecting a window, so geometry from a visually similar room
cannot leak into the comparison.  All panels then use the same inclusive-exclusive FFA map bounds.

The panels are FFA source art, AoM visual geometry under FFA's ``source_z = world_z - height``
projection, and AoM visual geometry in world-plan coordinates.  The latter two are references only;
the tool writes no product geometry.
"""
from __future__ import annotations

import argparse
from array import array
import dataclasses
import math
import os
import pathlib
import sys


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
EXTRACT_DIR = PROJECT_ROOT / "tools" / "extract"
sys.path.insert(0, str(EXTRACT_DIR))
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from aom_vita_geometry import clip_visual_room_ownership, extract_visual_meshes  # noqa: E402
from contact_sheet import connected_bounds, point_arg                             # noqa: E402
from derive_ffa_terrain import render_source_map                                  # noqa: E402
from ffa_rom import RomError, read_map_headers, read_map_rooms, resolve_rom        # noqa: E402
from geometry_preview import BACKGROUND, Mesh, transform_meshes, write_png         # noqa: E402


AOM_UNITS_PER_CELL = 30.0
ROOM_CELLS_W = 10
ROOM_CELLS_H = 8
DIVIDER_PX = 8


@dataclasses.dataclass(frozen=True)
class CorrespondenceWindow:
    map_index: int
    map_width: int
    map_height: int
    x0: int
    y0: int
    x1: int
    y1: int
    center: tuple[int, int] | None

    @property
    def room_count(self) -> int:
        return (self.x1 - self.x0) * (self.y1 - self.y0)

    @property
    def world_bounds(self) -> tuple[float, float, float, float]:
        return (float(self.x0 * ROOM_CELLS_W), float(self.y0 * ROOM_CELLS_H),
                float(self.x1 * ROOM_CELLS_W), float(self.y1 * ROOM_CELLS_H))

    def room_names(self) -> tuple[str, ...]:
        return tuple(
            f"M{self.map_index:04d}_{x:02d}_{y:02d}"
            for y in range(self.y0, self.y1)
            for x in range(self.x0, self.x1)
        )

    def manifest_rows(self) -> tuple[str, ...]:
        return tuple(
            f"${self.map_index:02x}\t{x}\t{y}\tM{self.map_index:04d}_{x:02d}_{y:02d}"
            for y in range(self.y0, self.y1)
            for x in range(self.x0, self.x1)
        )


def correspondence_window(map_index: int, ffa_grid: tuple[int, int], aom_grid: tuple[int, int],
                          center: tuple[int, int] | None, radius: int | None) -> CorrespondenceWindow:
    if map_index != 0:
        raise ValueError("one-to-one AoM registration is evidenced only for FFA map $00 / M0000")
    if ffa_grid != (16, 16):
        raise ValueError(f"FFA map $00 grid is {ffa_grid[0]}x{ffa_grid[1]}, expected 16x16")
    if aom_grid != (16, 17):
        raise ValueError(f"AoM M0000 grid is {aom_grid[0]}x{aom_grid[1]}, expected 16x17")
    x0, y0, x1, y1 = connected_bounds(ffa_grid[0], ffa_grid[1], center, radius)
    return CorrespondenceWindow(map_index, ffa_grid[0], ffa_grid[1], x0, y0, x1, y1, center)


def select_corresponding_aom_rooms(meshes: list[Mesh], window: CorrespondenceWindow,
                                   aom_grid: tuple[int, int]) -> list[Mesh]:
    owned = clip_visual_room_ownership(meshes, window.map_index, ROOM_CELLS_W, ROOM_CELLS_H,
                                       aom_grid[0], aom_grid[1])
    wanted = set(window.room_names())
    selected = [mesh for mesh in owned if mesh.name in wanted]
    names = {mesh.name for mesh in selected}
    if names != wanted or len(selected) != len(wanted):
        missing = sorted(wanted - names)
        raise ValueError(f"coordinate-locked AoM window retained {len(selected)}/{len(wanted)} room cells; "
                         f"first missing: {missing[0] if missing else 'duplicate room'}")
    return selected


def resize_nearest(rows: list[bytes], source_width: int, source_height: int,
                   target_width: int, target_height: int) -> list[bytes]:
    if len(rows) != source_height or any(len(row) != source_width * 3 for row in rows):
        raise ValueError("source raster dimensions do not match its RGB rows")
    output = []
    for y in range(target_height):
        source = rows[min(source_height - 1, y * source_height // target_height)]
        row = bytearray(target_width * 3)
        for x in range(target_width):
            source_x = min(source_width - 1, x * source_width // target_width)
            row[x * 3:x * 3 + 3] = source[source_x * 3:source_x * 3 + 3]
        output.append(bytes(row))
    return output


def _shade(height: float, low: float, high: float, facing: float) -> bytes:
    elevation = (height - low) / max(high - low, 1e-6)
    low_colour = (53.0, 86.0, 105.0)
    high_colour = (222.0, 186.0, 107.0)
    light = 0.55 + 0.45 * facing
    return bytes(max(0, min(255, round((low_colour[i] + (high_colour[i] - low_colour[i]) * elevation) * light)))
                 for i in range(3))


def rasterize_registered(meshes: list[Mesh], bounds: tuple[float, float, float, float],
                         width: int, height: int, *, source_projection: bool) \
        -> tuple[list[bytes], int, array]:
    """Rasterize into exact map bounds; no auto-fit or mesh-name-based translation is allowed."""
    if not meshes or width <= 0 or height <= 0:
        raise ValueError("registered raster needs non-empty geometry and dimensions")
    x0, z0, x1, z1 = bounds
    if x1 <= x0 or z1 <= z0:
        raise ValueError("registered raster bounds are empty")
    all_vertices = [point for mesh in meshes for point in mesh.vertices]
    low_y = min(point[1] for point in all_vertices)
    high_y = max(point[1] for point in all_vertices)
    pixels = bytearray(BACKGROUND * (width * height))
    depth = array("f", [-math.inf]) * (width * height)
    sampled_heights = array("f", [math.nan]) * (width * height)
    drawn = 0

    def projected(point: tuple[float, float, float]) -> tuple[float, float, float]:
        x, y, z = point
        return (x, z - y, z + y) if source_projection else (x, z, y)

    for mesh in meshes:
        for face in mesh.faces:
            world = tuple(mesh.vertices[index] for index in face)
            plane = tuple(projected(point) for point in world)
            screen = tuple(((point[0] - x0) * width / (x1 - x0),
                            (point[1] - z0) * height / (z1 - z0), point[2]) for point in plane)
            ax, ay, _ = screen[0]
            bx, by, _ = screen[1]
            cx, cy, _ = screen[2]
            denominator = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(denominator) < 1e-9:
                continue
            min_x = max(0, math.floor(min(point[0] for point in screen)))
            max_x = min(width - 1, math.ceil(max(point[0] for point in screen)))
            min_z = max(0, math.floor(min(point[1] for point in screen)))
            max_z = min(height - 1, math.ceil(max(point[1] for point in screen)))
            ab = tuple(world[1][i] - world[0][i] for i in range(3))
            ac = tuple(world[2][i] - world[0][i] for i in range(3))
            normal = (ab[1] * ac[2] - ab[2] * ac[1],
                      ab[2] * ac[0] - ab[0] * ac[2],
                      ab[0] * ac[1] - ab[1] * ac[0])
            normal_length = math.sqrt(sum(value * value for value in normal))
            facing = abs(normal[1]) / max(normal_length, 1e-9)
            average_y = sum(point[1] for point in world) / 3.0
            colour = _shade(average_y, low_y, high_y, facing)
            touched = False
            for py in range(min_z, max_z + 1):
                for px in range(min_x, max_x + 1):
                    sample_x, sample_y = px + 0.5, py + 0.5
                    wa = ((by - cy) * (sample_x - cx) + (cx - bx) * (sample_y - cy)) / denominator
                    wb = ((cy - ay) * (sample_x - cx) + (ax - cx) * (sample_y - cy)) / denominator
                    wc = 1.0 - wa - wb
                    if min(wa, wb, wc) < -1e-6:
                        continue
                    candidate = wa * screen[0][2] + wb * screen[1][2] + wc * screen[2][2]
                    at = py * width + px
                    if candidate <= depth[at]:
                        continue
                    depth[at] = candidate
                    sampled_heights[at] = (wa * world[0][1] + wb * world[1][1] + wc * world[2][1])
                    pixels[at * 3:at * 3 + 3] = colour
                    touched = True
            drawn += int(touched)
    rows = [bytes(pixels[y * width * 3:(y + 1) * width * 3]) for y in range(height)]
    return rows, drawn, sampled_heights


def overlay_room_grid(rows: list[bytes], width: int, height: int, window: CorrespondenceWindow,
                      pixels_per_cell: int) -> list[bytes]:
    output = [bytearray(row) for row in rows]
    room_w = ROOM_CELLS_W * pixels_per_cell
    room_h = ROOM_CELLS_H * pixels_per_cell
    grid_colour = bytes((78, 205, 230))
    center_colour = bytes((255, 82, 155))
    for x in range(0, width):
        if x % room_w:
            continue
        for y in range(height):
            output[y][x * 3:x * 3 + 3] = grid_colour
    for y in range(0, height):
        if y % room_h:
            continue
        for x in range(width):
            output[y][x * 3:x * 3 + 3] = grid_colour
    if window.center is not None:
        cx = (window.center[0] - window.x0) * room_w
        cy = (window.center[1] - window.y0) * room_h
        for x in range(cx, min(width, cx + room_w + 1)):
            for y in (cy, min(height - 1, cy + room_h)):
                output[y][x * 3:x * 3 + 3] = center_colour
        for y in range(cy, min(height, cy + room_h + 1)):
            for x in (cx, min(width - 1, cx + room_w)):
                output[y][x * 3:x * 3 + 3] = center_colour
    return [bytes(row) for row in output]


def combine_panels(panels: list[list[bytes]], width: int, height: int) -> list[bytes]:
    if any(len(panel) != height or any(len(row) != width * 3 for row in panel) for panel in panels):
        raise ValueError("registered comparison panels do not share dimensions")
    divider = bytes((232, 232, 232)) * DIVIDER_PX
    return [divider.join(panel[y] for panel in panels) for y in range(height)]


def write_manifest(path: pathlib.Path, window: CorrespondenceWindow) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    header = "ffa_map\troom_x\troom_y\taom_room\n"
    path.write_text(header + "\n".join(window.manifest_rows()) + "\n", encoding="utf-8")


def selftest() -> None:
    window = correspondence_window(0, (16, 16), (16, 17), (7, 5), 1)
    assert window.room_count == 9
    assert window.room_names()[3:6] == ("M0000_06_05", "M0000_07_05", "M0000_08_05")
    assert "M0000_07_06" in window.room_names()
    try:
        correspondence_window(1, (16, 16), (16, 17), (7, 5), 1)
    except ValueError:
        pass
    else:
        raise AssertionError("an unevidenced non-overworld mapping was accepted")

    meshes = []
    for room_y in range(17):
        for room_x in range(16):
            x0, z0 = room_x * 10.0, room_y * 8.0
            own = ((x0 + 1.0, 0.0, z0 + 1.0), (x0 + 2.0, 0.0, z0 + 1.0),
                   (x0 + 1.0, 1.0, z0 + 2.0))
            # The north-west state also contains a lookalike triangle in the selected window.
            # Ownership clipping must remove it before room-name selection.
            vertices = own
            faces = ((0, 1, 2),)
            if (room_x, room_y) == (0, 0):
                vertices += ((71.0, 4.0, 41.0), (72.0, 4.0, 41.0), (71.0, 4.0, 42.0))
                faces += ((3, 4, 5),)
            meshes.append(Mesh(f"M0000_{room_x:02d}_{room_y:02d}", vertices, faces))
    selected = select_corresponding_aom_rooms(meshes, window, (16, 17))
    assert len(selected) == 9 and all(mesh.name in window.room_names() for mesh in selected)
    assert all(point[1] < 4.0 for mesh in selected for point in mesh.vertices)
    rows, drawn, sampled = rasterize_registered(
        selected, window.world_bounds, 240, 192, source_projection=False)
    assert drawn == 9 and any(pixel != BACKGROUND for row in rows for pixel in
                              (row[index:index + 3] for index in range(0, len(row), 3)))
    assert sum(not math.isnan(value) for value in sampled) > 0
    assert len(overlay_room_grid(rows, 240, 192, window, 8)) == 192


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", help="base FFA ROM (or set FFA_ROM)")
    parser.add_argument("--archive", type=pathlib.Path,
                        help="Vita sk1.mpk (or set AOM_VITA_ARCHIVE)")
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM checkout supplying SMDL/MPK parsers (or set AOM_REPO)")
    parser.add_argument("--map", type=lambda value: int(value, 0), default=0)
    parser.add_argument("--center", type=point_arg)
    parser.add_argument("--radius", type=int)
    parser.add_argument("--pixels-per-cell", type=int, default=8)
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/screenshots/ffa-aom-correspondence.png")
    parser.add_argument("--manifest", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/raw/ffa-aom-correspondence.tsv")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: the exact 3x3 mapping retained its south room, rejected an unevidenced map, "
              "removed lookalike geometry from a differently named room, rasterized all 9 mapped cells, "
              "returned height samples, and preserved the coordinate grid (8/8 checks passed)")
        return 0
    if args.radius is not None and args.center is None:
        parser.error("--radius requires --center")

    try:
        archive = args.archive or (pathlib.Path(os.environ["AOM_VITA_ARCHIVE"])
                                   if "AOM_VITA_ARCHIVE" in os.environ else None)
        aom_repo = args.aom_repo or (pathlib.Path(os.environ["AOM_REPO"])
                                     if "AOM_REPO" in os.environ else None)
        if archive is None or not archive.is_file():
            raise ValueError("--archive or AOM_VITA_ARCHIVE must name Vita sk1.mpk")
        if aom_repo is None or not aom_repo.is_dir():
            raise ValueError("--aom-repo or AOM_REPO must name the AoM tooling checkout")
        if args.pixels_per_cell < 2:
            raise ValueError("--pixels-per-cell must be at least 2")
        rom, rom_source, note = resolve_rom(args.rom)
        header = read_map_headers(rom)[args.map]
        rooms = read_map_rooms(rom, header)
        raw_meshes, entry_count, aom_grid = extract_visual_meshes(archive, aom_repo, args.map)
        window = correspondence_window(args.map, (rooms.width, rooms.height), aom_grid,
                                       args.center, args.radius)
        normalized = transform_meshes(
            raw_meshes, lambda point: tuple(value / AOM_UNITS_PER_CELL for value in point))
        selected = select_corresponding_aom_rooms(normalized, window, aom_grid)

        source = render_source_map(rom, header, rooms, bytes(rom.data),
                                   (window.x0, window.y0, window.x1, window.y1))
        room_columns = window.x1 - window.x0
        room_rows = window.y1 - window.y0
        width = room_columns * ROOM_CELLS_W * args.pixels_per_cell
        height = room_rows * ROOM_CELLS_H * args.pixels_per_cell
        source = resize_nearest(source, room_columns * ROOM_CELLS_W * 16,
                                room_rows * ROOM_CELLS_H * 16, width, height)
        projected, projected_faces, _ = rasterize_registered(
            selected, window.world_bounds, width, height, source_projection=True)
        plan, plan_faces, _ = rasterize_registered(
            selected, window.world_bounds, width, height, source_projection=False)
        panels = [overlay_room_grid(panel, width, height, window, args.pixels_per_cell)
                  for panel in (source, projected, plan)]
        write_png(args.out, combine_panels(panels, width, height),
                  width * 3 + DIVIDER_PX * 2, height)
        write_manifest(args.manifest, window)
    except (FileNotFoundError, IndexError, OSError, RomError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    raw_faces = sum(len(mesh.faces) for mesh in raw_meshes)
    selected_faces = sum(len(mesh.faces) for mesh in selected)
    print(f"one-to-one registration: FFA map $00 (x,y) <-> AoM M0000_xx_yy; "
          f"AoM's appended y=16 row is outside the canonical FFA crop")
    print(f"window: rooms ({window.x0},{window.y0})..({window.x1 - 1},{window.y1 - 1}); "
          f"{window.room_count}/{window.room_count} exact room mappings")
    print(f"AoM: {entry_count} archive entries scanned; {len(selected)}/{window.room_count} named room states; "
          f"{selected_faces}/{raw_faces} visual triangles retained; projected {projected_faces}, plan {plan_faces}")
    print(f"wrote {args.out}: FFA source | AoM under FFA elevation projection | AoM world plan")
    print(f"wrote {args.manifest}: {window.room_count} explicit coordinate mappings from {rom_source}")
    print("scope: offline reference; the product never reads AoM assets, while separately authored plateau "
          "heights may be checked against this registration")
    if note:
        print(f"WARNING: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
