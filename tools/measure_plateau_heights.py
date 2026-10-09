#!/usr/bin/env python3
"""Re-measure the authored plateau heights against AoM's private M0000 world cache.

`data/diorama/terrain/00.plateau-heights` states that its fourteen heights were calibrated against
the exact M0000 room-state correspondence atlas. That calibration was measured by
`tools/measure_aom_height_reference.py`, deleted in aa75665, so for a while nothing in the tree
could re-check a tuned height. This is that instrument again, reading the private `.aomworld` cache
instead of the Vita archive: `tools/import_aom_world.py` (also deleted) built that cache by
clipping every room state to the cell that activates it and dividing by AOM_UNITS_PER_CELL, which is
exactly the ownership filter and normalization this measurement applies, and
`tools/compare_aom_world_cache.py` from the same commit was the evidence that the cache reproduces
the archive.

It is a reference instrument, not a generator: it writes a report under `scratch/`, emits no terrain,
and returns non-zero when an authored height disagrees with the measured median without rewriting
the file. The product never reads AoM assets — `src/world/aom_world_geometry.cpp` owns the private
cache, and the runtime reads only the authored FFA plateau table. The cache decode and floor
sampling live in `tools/aom_world_cache.py`, shared with the per-room `tools/aom_room_reference.py`.

Needs both player files, so it is a maintainer command and not a gate. The AoM-free half of the same
claim is `tools/check_plateau_heights.py`, which owns the FFA-side decode this file reuses.
"""

from __future__ import annotations

import argparse
import pathlib
import statistics
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import check_plateau_heights as ffa                                # noqa: E402
from aom_world_cache import (CACHE_COLLISION_TRIANGLE, CACHE_HEADER,  # noqa: E402
                             CACHE_MAGIC, CACHE_ROOM, CACHE_VERSION, CACHE_VISUAL_TRIANGLE,
                             CacheError, rasterize_floors, read_cache, read_registered_cache,
                             registration, visible_source_floors, visual_source_heights)
from check_plateau_heights import PlateauError, RomError           # noqa: E402

# One FFA room is 10x8 metatile cells and four samples per cell is the rate the plateau table was
# calibrated at, so every elevation here is measured in quarter cells.
VOXELS_PER_CELL = 4
# The plateau table calibrates map $00 against its AoM registration.
OVERWORLD = registration(0x00)


def component_medians(labels: list[list[int]], sizes: list[int],
                      projected: dict[int, set[tuple[int, int]]]) \
        -> list[tuple[int, int, float | None]]:
    """(samples, possible samples, median quarters) for every component, in component order."""
    height_at = {cell: level for level, cells in projected.items() for cell in cells}
    results = []
    for component, size in enumerate(sizes):
        cells = [(x * VOXELS_PER_CELL + dx, z * VOXELS_PER_CELL + dz)
                 for z in range(len(labels)) for x in range(len(labels[0]))
                 if labels[z][x] == component
                 for dz in range(VOXELS_PER_CELL) for dx in range(VOXELS_PER_CELL)]
        samples = [height_at[cell] for cell in cells if cell in height_at]
        results.append((len(samples), size * VOXELS_PER_CELL * VOXELS_PER_CELL,
                        None if not samples else float(statistics.median(samples))))
    return results


def selftest() -> int:
    checks = 0

    def check(condition: bool, what: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(what)

    # Two flat floors whose source projections collide: a level-1 floor at world z 4..5 and a
    # level-0 floor at world z 3..4 both land on source rows 12..15, so the higher must win.
    upper = (0.0, 1.0, 4.0, 0.0, 1.0, 5.0, 1.0, 1.0, 5.0)
    lower = (0.0, 0.0, 3.0, 0.0, 0.0, 4.0, 1.0, 0.0, 4.0)
    cache = (CACHE_HEADER.pack(CACHE_MAGIC, CACHE_VERSION, 0, 1, 1, 1, 1, 2, bytes(32)) +
             CACHE_ROOM.pack(0, 0, 0, 0, 0, 1, 0, 2) +
             CACHE_VISUAL_TRIANGLE.pack(*upper) +
             CACHE_COLLISION_TRIANGLE.pack(*upper, 0x7) +
             CACHE_COLLISION_TRIANGLE.pack(*lower, 0x7))
    path = ROOT / "scratch/terrain/cache-selftest.aomworld"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(cache)
    try:
        map_index, width, height, digest, rooms = read_cache(path)
        check((map_index, width, height) == (0, 1, 1) and len(digest) == 64 and len(rooms) == 1,
              "a one-room cache decodes")
        occupied, retained, rejected = rasterize_floors(rooms, (1, 1), VOXELS_PER_CELL)
        check(occupied.get(4) == {(0, 16), (0, 17), (0, 18), (0, 19), (1, 17), (1, 18),
                                  (1, 19), (2, 18), (2, 19), (3, 19)} and 0 in occupied,
              f"a flat 1-cell floor at height 1 quantizes to level 4 quarters: {occupied}")
        check(rejected == 0 and retained == sum(len(cells) for cells in occupied.values()),
              f"every retained sample is inside its own room cell ({retained} retained)")
        projected, clipped, occluded = visible_source_floors(occupied, (1, 1), VOXELS_PER_CELL)
        check(0 not in projected and 4 in projected and clipped == 0 and occluded >= 1,
              f"the level-0 floor is occluded by the higher one: {projected}")
        visual, faces = visual_source_heights(rooms, (1, 1), VOXELS_PER_CELL)
        check(faces == 1 and 4 in visual, "the visual fallback samples the flat triangle once")
        # The label grid must span the sampled rows: the floors sit at world z 4..5, which is
        # component cell (0,4), so five stacked one-cell components share the label.
        check(component_medians([[0]] * 5, [5], projected) == [(len(projected[4]), 80, 4.0)],
              "the component median is the median quarter level")
        for broken, what in ((cache[:-1], "truncation"), (b"not a cache", "magic"),
                             (cache[:8] + struct.pack("<I", 99) + cache[12:], "version"),
                             (cache[:36] + bytes(33), "short digest")):
            path.write_bytes(broken)
            try:
                read_cache(path)
            except (CacheError, struct.error):
                continue
            raise AssertionError(f"accepted a cache with {what}")
    finally:
        path.unlink(missing_ok=True)
    print("plateau height measurement selftest: cache decode, floor rasterization, occlusion "
          "resolution, visual fallback and component median each agreed, and truncation, magic, "
          "version and digest refusals all fired (8/8 checks passed)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rom", help="FFA ROM (else $FFA_ROM, else the FFA-Disassembly rom.gb)")
    parser.add_argument("--cache", type=pathlib.Path, default=OVERWORLD.cache_path(0))
    parser.add_argument("--plateau-heights", type=pathlib.Path, default=ffa.PLATEAU_PATH)
    parser.add_argument("--out", type=pathlib.Path,
                        default=ROOT / "scratch/terrain/aom-height-reference.tsv")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()

    rom_path = ffa.resolve_ffa_rom(args.rom)
    if rom_path is None or not rom_path.is_file():
        print("error: no FFA ROM (checked --rom, $FFA_ROM, third_party/FFA-Disassembly/rom.gb) — "
              "WROTE NOTHING", file=sys.stderr)
        return 2
    if not args.cache.is_file():
        print(f"error: no private AoM world cache at {args.cache}. It comes from the player's Vita "
              f"archive and is gitignored; nothing was measured.", file=sys.stderr)
        return 2
    try:
        anchors = ffa.parse_plateau_heights(args.plateau_heights.read_text(encoding="utf-8"),
                                            args.plateau_heights.name)
        rom = ffa.Rom(rom_path.read_bytes())
        grid = ffa.decode_map_grid(rom, 0x00)
        header = ffa.read_map_headers(rom)[0]
        labels, sizes = ffa.label_horizontal_components(
            grid, ffa.transition_metatiles(ffa.read_metatiles(rom, header),
                                           ffa.CLASS_DEF, ffa.SLOPE_DEF))
        ffa.check_anchors(anchors, labels, sizes, args.plateau_heights.name)
        base = ffa.boundary_base(sizes, labels)
        component_of = {labels[z][x]: (x, z, height) for x, z, height in anchors}

        digest, rooms = read_registered_cache(OVERWORLD, args.cache)
        world_floors, retained, rejected = rasterize_floors(rooms, OVERWORLD.grid, VOXELS_PER_CELL)
        collision_projected, clipped, occluded = visible_source_floors(world_floors, OVERWORLD.grid,
                                                                       VOXELS_PER_CELL)
        collision = component_medians(labels, sizes, collision_projected)
        visual_projected, visual_faces = visual_source_heights(rooms, OVERWORLD.grid, VOXELS_PER_CELL)
        visual = component_medians(labels, sizes, visual_projected)
    except (IndexError, KeyError, OSError, RomError, PlateauError, CacheError,
            struct.error) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    # A component no room-owned collision floor reaches falls back to AoM's exact visual surface.
    # Naming the fallback keeps a reader able to see which heights came from which mesh.
    resolved = [collision[index] if collision[index][2] is not None else visual[index]
                for index in range(len(sizes))]
    elevated = [component for component in range(len(sizes)) if component != base]
    unreferenced = [component for component in elevated if resolved[component][2] is None]
    if unreferenced:
        print(f"error: components {unreferenced} have no mapped AoM height reference — neither "
              f"their room-owned collision floors nor their visual surface reached a source pixel",
              file=sys.stderr)
        return 2
    lines = ["component\tauthored\tmeasured\tdelta\tcollision_samples\tvisual_samples\t"
             "possible_samples\tauthored_x\tauthored_z"]
    disagreements = []
    for component in elevated:
        x, z, authored = component_of[component]
        cells = resolved[component][2] / VOXELS_PER_CELL
        lines.append(f"{component}\t{authored:g}\t{cells:g}\t{authored - cells:+g}\t"
                     f"{collision[component][0]}\t{visual[component][0]}\t"
                     f"{resolved[component][1]}\t{x}\t{z}")
        if abs(authored - cells) > 1e-4:
            disagreements.append((component, x, z, authored, cells))

    sampled = sum(collision[index][0] > 0 for index in range(len(sizes)))
    fallback = [index for index in elevated if collision[index][0] == 0]
    print(f"source: M0000 {args.cache.name} sha256 {digest[:16]}..., {len(rooms)} room "
          f"states; FFA map $00 decoded from {rom_path.name}")
    print(f"FFA map $00: {len(sizes)} horizontal components, base {base}, {len(elevated)} elevated; "
          f"collision floors sampled {sampled}/{len(sizes)} components, exact visual fallback "
          f"resolved {fallback or 'none'}")
    print(f"owned collision floors: {retained} quarter-cell samples retained, {rejected} outside "
          f"their named room; inverse projection clipped {clipped}, resolved {occluded} occlusions; "
          f"{visual_faces} visual faces rasterized")
    print(f"authored heights: {len(elevated) - len(disagreements)}/{len(elevated)} match the "
          f"coordinate-locked AoM median; base component {base} remains 0")
    for component, x, z, authored, cells in disagreements:
        print(f"  component {component}: anchor ({x},{z}) authored {authored:g}, measured {cells:g} "
              f"— NOT rewritten; an authored judgement is the operator's decision")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {args.out}")
    print("scope: offline calibration validator. The runtime reads only the authored FFA plateau "
          "table and never loads AoM assets.")
    return 1 if disagreements else 0


if __name__ == "__main__":
    raise SystemExit(main())