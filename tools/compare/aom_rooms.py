"""A picture of every room of FFA that Adventures of Mana remade, for the third column of the comparison (plan 0196).

The other remake shows what a thing is and, above all, how high it lies; nothing of it goes into the game or into git.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np

from compare.aom_archive import Archive, Model
from compare.aom_draw import DOWN, UP, Canvas

TABLE = Path(__file__).with_name("aom_rooms.txt")
LAND = 0x00
COLUMNS, ROWS = 10, 8
# As tools/story/album.lua frames ours: outdoors what a room borders on shows as well.
OUTDOORS_ACROSS, INDOORS_ACROSS, HIGH = 13, 10.4, 0.8
# How far a cliff may reach up a picture past the room it stands in, in cells.
MARGIN = 14

Room = tuple[int, int, int]


def counterparts() -> dict[Room, tuple[int, int, int, float, float]]:
    """FFA's room -> the other game's map, its room and the cell of that room FFA's first cell lies on."""
    found = {}
    for line in TABLE.read_text().splitlines():
        if line and not line.startswith("#"):
            ffa_map, x, z, aom_map, aom_x, aom_z, right, down = line.split()[:8]
            found[int(ffa_map, 16), int(x), int(z)] = int(aom_map[1:]), int(aom_x), int(aom_z), float(right), float(down)
    return found


def ground_height(models: list[Model], x: float, z: float) -> float:
    """The height most of the ground of the room at x,z lies at."""
    heights, areas = [], []
    for model in models:
        a, b, c = model.corners[:, 0], model.corners[:, 1], model.corners[:, 2]
        across = np.cross(b - a, c - a)
        middle = model.corners.mean(1)
        flat = ((np.abs(across[:, 1]) > 0.9 * np.linalg.norm(across, axis=1)) & (middle[:, 0] > x) & (middle[:, 0] < x + COLUMNS)
                & (middle[:, 2] > z) & (middle[:, 2] < z + ROWS))
        heights.append(middle[flat, 1])
        areas.append(np.abs(across[flat, 1]))
    height, area = np.concatenate(heights), np.concatenate(areas)
    if not len(height):
        return 0.0
    order = np.argsort(height)
    summed = np.cumsum(area[order])
    return float(height[order][np.searchsorted(summed, summed[-1] / 2)])


def furnished(archive: Archive, room) -> list[Model]:
    return [archive.model(room)] + [archive.object(name).standing_at(at, turn) for name, at, turn in archive.placed(room)]


def draw(archive: Archive, models: list[Model], canvas: Canvas) -> None:
    for faint in (False, True):
        for model in models:
            canvas.draw(archive, model, faint)


def take(apk: Path, rooms: list[Room], save) -> int:
    """Calls save(room, pixels) for each of FFA's rooms that has a counterpart; how many had."""
    archive, table = Archive(apk), counterparts()
    land = {(room.x, room.z): furnished(archive, room) for room in archive.rooms(LAND)} if any(r[0] == LAND for r in rooms) else {}
    count = 0
    for row in range(1 + max((room[2] for room in rooms if room[0] == LAND), default=-1)):
        wanted = [room for room in rooms if room[0] == LAND and room[2] == row]
        # A row of rooms at a time, with the rows it borders on and the one whose cliffs may stand before it.
        canvas = Canvas(-2, row * ROWS - MARGIN / 2, 162, (row + 1) * ROWS + MARGIN / 2)
        near = [model for (_, z), models in land.items() if row - 2 <= z <= row + 2 for model in models]
        if wanted:
            draw(archive, near, canvas)
        for room in wanted:
            x, z = room[1] * COLUMNS, row * ROWS
            height = ground_height(land.get((room[1], row), near[:1]), x, z)
            save(room, canvas.cut(x + COLUMNS / 2, height, z + ROWS / 2, OUTDOORS_ACROSS, OUTDOORS_ACROSS * HIGH))
            count += 1
    maps: dict[int, dict] = {}
    for room in rooms:
        if room[0] == LAND or room not in table:
            continue
        aom_map, aom_x, aom_z, right, down = table[room]
        placed = maps.setdefault(aom_map, {(found.x, found.z): found for found in archive.rooms(aom_map)}).get((aom_x, aom_z))
        if placed is None:
            continue
        models, x, z = furnished(archive, placed), placed.left + right, placed.top + down
        height = ground_height(models[:1], x, z)
        slip = height * UP / DOWN
        canvas = Canvas(x - 1, z - slip - 2, x + COLUMNS + 1, z - slip + ROWS + 2)
        draw(archive, models, canvas)
        save(room, canvas.cut(x + COLUMNS / 2, height, z + ROWS / 2, INDOORS_ACROSS, INDOORS_ACROSS * HIGH))
        count += 1
    return count
