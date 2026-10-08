"""FFA map-$00 open land per cell, reported beside AoM's walkability by the terrain tools.

FFA is not a drafting input (G001: AoM owns the world layout). Actors still collide against FFA
tiles (love/game/map00_tile_collision.lua), so the authoring report counts where the two disagree.
Open land is `$30` in the metatile's land bits, collision_classes' transcription of
checkTileCollision .land; half and door-dependent tiles count as blocked at cell granularity.
"""

from __future__ import annotations

import sys
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools" / "extract"))

import check_plateau_heights as plateaus                                # noqa: E402
from collision_classes import FIELDS                                    # noqa: E402
from ffa_rom import Rom, read_map_headers, read_metatiles               # noqa: E402

LAND_MASK, LAND_LABELS = next(value for name, value in FIELDS.items() if name.startswith("land "))
OPEN_LAND = LAND_MASK


def land_class(word: int) -> str:
    """open / half / door, from collision_classes' transcription of checkTileCollision .land."""
    land = word & LAND_MASK
    return "open" if land == OPEN_LAND else ("door" if land == 0 else "half")


class FfaMapCells:
    """Every map-$00 cell's open-land bit, decoded once from the player's ROM."""

    def __init__(self, rom: Rom) -> None:
        metatiles = read_metatiles(rom, read_map_headers(rom)[0])
        open_tiles = [land_class(m.attr_a | m.attr_b << 8) == "open" for m in metatiles]
        self.grid = [[open_tiles[index] for index in row] for row in plateaus.decode_map_grid(rom)]

    def open_land(self, x: int, z: int) -> bool:
        """Map-space cell; False outside map $00."""
        return 0 <= z < len(self.grid) and 0 <= x < len(self.grid[0]) and self.grid[z][x]
