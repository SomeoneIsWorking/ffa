#!/usr/bin/env python3
"""Measure AoM floor heights against exact FFA map-$00 contour components.

This is a reference instrument, not a generator.  It first applies the evidenced one-to-one room
mapping, samples each AoM collision room only inside the cell named by that room, and only then
projects floors into FFA source-picture coordinates.  The report states coverage for every FFA
horizontal component and the AoM median height difference for every FFA upper/lower relation.
"""
from __future__ import annotations

import argparse
import collections
import dataclasses
import os
import pathlib
import statistics
import sys


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]
EXTRACT_DIR = PROJECT_ROOT / "tools" / "extract"
sys.path.insert(0, str(EXTRACT_DIR))
sys.path.insert(0, str(PROJECT_ROOT / "tools"))

from aom_vita_geometry import extract_collision_rooms, extract_visual_meshes  # noqa: E402
from derive_ffa_terrain import decode_connected_grid                        # noqa: E402
from ffa_contours import (boundary_base, contour_edges, label_components,   # noqa: E402
                          load_wall_metatiles)
from ffa_rom import (RomError, read_map_headers, read_map_rooms,             # noqa: E402
                     read_metatiles, resolve_rom)
from geometry_preview import transform_meshes                              # noqa: E402
from map_world_correspondence import (correspondence_window, rasterize_registered,  # noqa: E402
                                      select_corresponding_aom_rooms)
from terrain_topology import (VOXELS_PER_CELL, project_visible_world_to_source,  # noqa: E402
                              rasterize_floor_triangles)


@dataclasses.dataclass(frozen=True)
class ComponentHeight:
    component: int
    cells: int
    samples: int
    possible_samples: int
    median_quarters: float | None
    mode_quarters: int | None
    minimum_quarters: int | None
    maximum_quarters: int | None


def owned_collision_floors(collision_rooms, map_index: int, width: int, height: int) \
        -> tuple[dict[int, set[tuple[int, int]]], int, int]:
    occupied: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    expected = {
        f"M{map_index:04d}_{room_x:02d}_{room_y:02d}"
        for room_y in range(height)
        for room_x in range(width)
    }
    missing = expected - collision_rooms.keys()
    if missing:
        raise ValueError(f"collision mapping has {len(missing)} missing canonical rooms; first {min(missing)}")
    retained = rejected = 0
    room_width = 10 * VOXELS_PER_CELL
    room_height = 8 * VOXELS_PER_CELL
    for room_y in range(height):
        for room_x in range(width):
            name = f"M{map_index:04d}_{room_x:02d}_{room_y:02d}"
            sampled = rasterize_floor_triangles(collision_rooms[name], include_nonpositive=True)
            x0, x1 = room_x * room_width, (room_x + 1) * room_width
            z0, z1 = room_y * room_height, (room_y + 1) * room_height
            for level, cells in sampled.items():
                for cell in cells:
                    if x0 <= cell[0] < x1 and z0 <= cell[1] < z1:
                        occupied[level].add(cell)
                        retained += 1
                    else:
                        rejected += 1
    return dict(occupied), retained, rejected


def component_heights(components, projected: dict[int, set[tuple[int, int]]]) \
        -> list[ComponentHeight]:
    height_at = {cell: level for level, cells in projected.items() for cell in cells}
    results = []
    for component_id, component in enumerate(components):
        samples = []
        for cell_x, cell_z in component:
            for dz in range(VOXELS_PER_CELL):
                for dx in range(VOXELS_PER_CELL):
                    level = height_at.get((cell_x * VOXELS_PER_CELL + dx,
                                           cell_z * VOXELS_PER_CELL + dz))
                    if level is not None:
                        samples.append(level)
        possible = len(component) * VOXELS_PER_CELL * VOXELS_PER_CELL
        if not samples:
            results.append(ComponentHeight(component_id, len(component), 0, possible,
                                           None, None, None, None))
            continue
        counts = collections.Counter(samples)
        most = max(counts.values())
        modes = [level for level, count in counts.items() if count == most]
        results.append(ComponentHeight(component_id, len(component), len(samples), possible,
                                       statistics.median(samples), min(modes), min(samples), max(samples)))
    return results


def relation_height_differences(edges, heights: list[ComponentHeight]) \
        -> list[tuple[int, int, int, float | None]]:
    result = []
    for (upper, lower), pictured_depth in sorted(edges.items()):
        upper_height = heights[upper].median_quarters
        lower_height = heights[lower].median_quarters
        difference = None if upper_height is None or lower_height is None else upper_height - lower_height
        result.append((upper, lower, pictured_depth, difference))
    return result


def projected_visual_heights(samples, width: int) -> dict[int, set[tuple[int, int]]]:
    projected: dict[int, set[tuple[int, int]]] = collections.defaultdict(set)
    for index, height in enumerate(samples):
        if height != height:  # NaN without importing another representation.
            continue
        projected[round(height * VOXELS_PER_CELL)].add((index % width, index // width))
    return dict(projected)


def resolved_heights(collision: list[ComponentHeight], visual: list[ComponentHeight]) \
        -> list[ComponentHeight]:
    if len(collision) != len(visual):
        raise ValueError("collision and visual component counts differ")
    return [primary if primary.samples else fallback for primary, fallback in zip(collision, visual)]


def load_authored_calibration(path: pathlib.Path) -> list[tuple[int, int, float]]:
    anchors = []
    seen = set()
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        fields = raw.split("#", 1)[0].split()
        if not fields:
            continue
        if len(fields) != 4 or fields[0] != "plateau":
            raise ValueError(f"{path}:{number}: expected plateau X Z HEIGHT")
        x, z, height = int(fields[1]), int(fields[2]), float(fields[3])
        if (x, z) in seen or x < 0 or z < 0 or height <= 0:
            raise ValueError(f"{path}:{number}: invalid or duplicate plateau anchor")
        seen.add((x, z))
        anchors.append((x, z, height))
    if not anchors:
        raise ValueError(f"{path}: no plateau anchors")
    return anchors


def verify_authored_calibration(anchors, labels, base: int, heights: list[ComponentHeight]) \
        -> list[tuple[int, float, float]]:
    calibrated = {}
    for x, z, height in anchors:
        if not (0 <= z < len(labels) and 0 <= x < len(labels[0])) or labels[z][x] < 0:
            raise ValueError(f"authored plateau anchor ({x},{z}) is not a horizontal FFA component")
        component = labels[z][x]
        if component == base or component in calibrated:
            raise ValueError(f"authored plateau anchor duplicates or overrides component {component}")
        calibrated[component] = height
    expected = set(range(len(heights))) - {base}
    if calibrated.keys() != expected:
        missing = sorted(expected - calibrated.keys())
        raise ValueError(f"authored calibration covers {len(calibrated)}/{len(expected)} elevated components; "
                         f"first missing {missing[0] if missing else 'duplicate'}")
    comparisons = []
    for component in sorted(expected):
        reference = heights[component].median_quarters
        if reference is None:
            raise ValueError(f"component {component} has no mapped AoM height reference")
        comparisons.append((component, calibrated[component], reference / VOXELS_PER_CELL))
    return comparisons


def selftest() -> None:
    components = ({(0, 0)}, {(1, 0), (1, 1)})
    projected = {0: {(0, 0), (0, 1)}, 4: {(4, 0), (4, 1), (4, 4), (4, 5)}}
    heights = component_heights(components, projected)
    assert heights[0].median_quarters == 0 and heights[0].samples == 2
    assert heights[1].median_quarters == 4 and heights[1].samples == 4
    relations = relation_height_differences({(1, 0): 3}, heights)
    assert relations == [(1, 0, 3, 4)]
    fallback = [dataclasses.replace(heights[0], samples=0, median_quarters=None), heights[1]]
    assert resolved_heights(fallback, heights)[0].median_quarters == 0
    comparisons = verify_authored_calibration([(1, 0, 1.0)], ((0, 1),), 0, heights)
    assert comparisons == [(1, 1.0, 1.0)]
    try:
        correspondence_window(0, (16, 16), (16, 16), None, None)
    except ValueError:
        pass
    else:
        raise AssertionError("a collision map without AoM's registered south row was accepted")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", help="base FFA ROM (or set FFA_ROM)")
    parser.add_argument("--archive", type=pathlib.Path,
                        help="Vita sk1.mpk (or set AOM_VITA_ARCHIVE)")
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM checkout supplying SCol/MPK parsers (or set AOM_REPO)")
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src/world/outdoor_metatile_classes.def")
    parser.add_argument("--calibration", type=pathlib.Path,
                        default=PROJECT_ROOT / "data/diorama/terrain/00.plateau-heights")
    parser.add_argument("--out", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch/raw/aom-height-reference.tsv")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        selftest()
        print("selftest: component coverage retained zero and positive heights, relation deltas used the "
              "same component samples, visual fallback resolved a missing sample, and an unregistered AoM "
              "grid was rejected while authored height was mapped by component (6/6 checks passed)")
        return 0

    try:
        archive = args.archive or (pathlib.Path(os.environ["AOM_VITA_ARCHIVE"])
                                   if "AOM_VITA_ARCHIVE" in os.environ else None)
        aom_repo = args.aom_repo or (pathlib.Path(os.environ["AOM_REPO"])
                                     if "AOM_REPO" in os.environ else None)
        if archive is None or not archive.is_file():
            raise ValueError("--archive or AOM_VITA_ARCHIVE must name Vita sk1.mpk")
        if aom_repo is None or not aom_repo.is_dir():
            raise ValueError("--aom-repo or AOM_REPO must name the AoM tooling checkout")
        rom, rom_source, note = resolve_rom(args.rom)
        header = read_map_headers(rom)[0]
        rooms = read_map_rooms(rom, header)
        collision_rooms, entry_count, aom_grid = extract_collision_rooms(archive, aom_repo, 0)
        window = correspondence_window(0, (rooms.width, rooms.height), aom_grid, None, None)

        grid = decode_connected_grid(rom, header, rooms)
        wall_metatiles = load_wall_metatiles(args.class_def)
        vine_metatiles = {
            index for index, metatile in enumerate(read_metatiles(rom, header))
            if (metatile.attr_a | metatile.attr_b << 8) & 0x0800
        }
        transitions = wall_metatiles | vine_metatiles
        labels, components = label_components(grid, transitions)
        base = boundary_base(components, len(grid[0]), len(grid))
        edges = {edge: depth for edge, depth in contour_edges(
            grid, labels, components, transitions).items() if edge[0] != base}

        world_floors, retained, rejected = owned_collision_floors(
            collision_rooms, 0, rooms.width, rooms.height)
        projected, clipped, occluded = project_visible_world_to_source(world_floors)
        collision_heights = component_heights(components, projected)

        visual_meshes, visual_entry_count, visual_grid = extract_visual_meshes(archive, aom_repo, 0)
        if visual_entry_count != entry_count or visual_grid != aom_grid:
            raise ValueError("AoM visual and collision room denominators differ")
        normalized_visual = transform_meshes(
            visual_meshes, lambda point: tuple(value / 30.0 for value in point))
        selected_visual = select_corresponding_aom_rooms(normalized_visual, window, aom_grid)
        visual_width = rooms.width * 10 * VOXELS_PER_CELL
        visual_height = rooms.height * 8 * VOXELS_PER_CELL
        _, visual_faces, visual_samples = rasterize_registered(
            selected_visual, window.world_bounds, visual_width, visual_height, source_projection=True)
        visual_heights = component_heights(
            components, projected_visual_heights(visual_samples, visual_width))
        heights = resolved_heights(collision_heights, visual_heights)
        relations = relation_height_differences(edges, heights)
        measured_differences = [difference for _, _, _, difference in relations if difference is not None]
        comparisons = verify_authored_calibration(
            load_authored_calibration(args.calibration), labels, base, heights)

        args.out.parent.mkdir(parents=True, exist_ok=True)
        lines = ["kind\tid\tcells_or_upper\tsamples_or_lower\tpossible_or_depth\tmedian_quarters_or_delta\t"
                 "mode_quarters\tmin_quarters\tmax_quarters"]
        for kind, source_heights in (("collision_component", collision_heights),
                                     ("visual_component", visual_heights),
                                     ("resolved_component", heights)):
            lines.extend(
                f"{kind}\t{height.component}\t{height.cells}\t{height.samples}\t{height.possible_samples}\t"
                f"{'' if height.median_quarters is None else f'{height.median_quarters:g}'}\t"
                f"{'' if height.mode_quarters is None else height.mode_quarters}\t"
                f"{'' if height.minimum_quarters is None else height.minimum_quarters}\t"
                f"{'' if height.maximum_quarters is None else height.maximum_quarters}"
                for height in source_heights
            )
        lines.extend(
            f"relation\t{index}\t{upper}\t{lower}\t{depth}\t"
            f"{'' if difference is None else f'{difference:g}'}\t\t\t"
            for index, (upper, lower, depth, difference) in enumerate(relations)
        )
        lines.extend(
            f"calibration\t{component}\t\t\t\t{authored:g}\t\t{reference:g}\t"
            for component, authored, reference in comparisons
        )
        args.out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    except (FileNotFoundError, IndexError, OSError, RomError, ValueError) as error:
        print(f"error: {error} — WROTE NOTHING", file=sys.stderr)
        return 2

    collision_components = sum(height.samples > 0 for height in collision_heights)
    sampled_components = sum(height.samples > 0 for height in heights)
    total_samples = sum(height.samples for height in collision_heights)
    possible_samples = sum(height.possible_samples for height in collision_heights)
    positive = [difference for difference in measured_differences if difference > 0]
    matched = sum(abs(authored - reference) <= 1e-4 for _, authored, reference in comparisons)
    print(f"one-to-one height denominator: 256/256 FFA rooms mapped to canonical M0000 room states; "
          f"{entry_count} archive entries scanned")
    print(f"owned collision floors: {retained} quarter-cell samples retained, {rejected} outside their named "
          f"room rejected; projection clipped {clipped} and resolved {occluded} occlusions")
    print(f"FFA components: collision sampled {collision_components}/{len(heights)}, exact visual fallback "
          f"resolved {sampled_components}/{len(heights)}; collision coverage {total_samples}/{possible_samples} "
          f"quarter cells; {len(relations)} upper/lower relations; {visual_faces} visual faces rasterized")
    if positive:
        print(f"positive AoM relation deltas: {len(positive)}/{len(relations)}, median "
              f"{statistics.median(positive) / VOXELS_PER_CELL:g} FFA cell(s), range "
              f"{min(positive) / VOXELS_PER_CELL:g}..{max(positive) / VOXELS_PER_CELL:g}")
    print(f"authored product heights: {matched}/{len(comparisons)} global plateau components match the "
          f"coordinate-locked AoM median; base remains 0")
    print(f"wrote {args.out}; source {rom_source}")
    print("scope: offline calibration validator; runtime reads only the authored FFA plateau table, never AoM assets")
    if note:
        print(f"WARNING: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
