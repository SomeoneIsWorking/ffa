#!/usr/bin/env python3
"""Generate diagnostic map-$00 voxel supports from registered AoM geometry.

AoM is not a runtime dependency. This tool reads a user-supplied AoM checkout/archive and writes a
private comparison cache under ``scratch/``. It deliberately cannot install that cache as runtime
terrain: closing sampled floors into support boxes invents visible walls that do not exist in the
SMDL render mesh.
"""
from __future__ import annotations

import argparse
import importlib.util
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from terrain_topology import (CollisionStats, exclude_rooms, format_supports, pack_supports, parse_scol,  # noqa: E402
                              parse_seed_supports, rasterize_floor_triangles, rectangle_cells,
                              project_visible_world_to_source,
                              retain_anchored_components, retain_evidenced_rooms, selftest,
                              subtract_occupied, Triangle, VOXELS_PER_CELL)
from aom_vita_geometry import extract_visual_meshes, map_entries  # noqa: E402


ROOMS_W = 16
ROOMS_H = 16
PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[1]


def load_cliff_metatiles(path: pathlib.Path) -> set[int]:
    pattern = re.compile(r"FFA_OUTDOOR_METATILE\((0x[0-9a-fA-F]+),\s*(kCliff(?:Wall|CornerW|CornerE|Shadow))\)")
    tiles = {int(match.group(1), 16) for match in pattern.finditer(path.read_text(encoding="utf-8"))}
    if not tiles:
        raise ValueError(f"read no cliff metatiles from {path}")
    return tiles


def load_ffa_anchors(rom_path: pathlib.Path, class_def: pathlib.Path) \
        -> tuple[set[tuple[int, int]], set[tuple[int, int]], int, int, set[tuple[int, int]]]:
    extract_dir = pathlib.Path(__file__).resolve().parent / "extract"
    sys.path.insert(0, str(extract_dir))
    from ffa_rom import Rom, decode_room_tiles, read_map_headers, read_map_rooms, read_metatiles, room_tile_stream

    rom = Rom(rom_path.read_bytes())
    header = read_map_headers(rom)[0]
    rooms = read_map_rooms(rom, header)
    if rooms.width != ROOMS_W or rooms.height != ROOMS_H or rooms.encoding != 0:
        raise ValueError(f"FFA map $00 is {rooms.width}x{rooms.height} encoding {rooms.encoding}, expected 16x16 RLE")
    cliff_tiles = load_cliff_metatiles(class_def)
    # The ROM's own $0800 attribute bit names the climbable-vine metatiles; it is not a hard-coded
    # tile list. Those tiles mark a traversable cliff face.
    vine_tiles = {i for i, mt in enumerate(read_metatiles(rom, header)) if (mt.attr_a | (mt.attr_b << 8)) & 0x0800}
    evidence_tiles = cliff_tiles | vine_tiles
    anchors = set()
    evidence_rooms = set()
    evidence_cells = 0
    vine_cells = set()
    wall_cells = set()
    for room_y in range(ROOMS_H):
        for room_x in range(ROOMS_W):
            tiles = decode_room_tiles(rom, header.room_bank, room_tile_stream(rom, header, rooms, room_x, room_y),
                                      rooms.rle_size)
            for index, metatile in enumerate(tiles):
                if metatile not in evidence_tiles:
                    continue
                evidence_cells += 1
                evidence_rooms.add((room_x, room_y))
                cell_x = room_x * 10 + index % 10
                cell_z = room_y * 8 + index // 10
                wall_cells.add((cell_x, cell_z))
                if metatile in vine_tiles:
                    vine_cells.add((cell_x, cell_z))
                # AoM caps meet the FFA wall picture on either side of its one-cell footprint. A
                # one-cell halo connects the cap component without admitting unrelated room data.
                for z in range((cell_z - 1) * VOXELS_PER_CELL, (cell_z + 2) * VOXELS_PER_CELL):
                    for x in range((cell_x - 1) * VOXELS_PER_CELL, (cell_x + 2) * VOXELS_PER_CELL):
                        if x >= 0 and z >= 0:
                            anchors.add((x, z))
    return anchors, evidence_rooms, evidence_cells, len(cliff_tiles), vine_cells, wall_cells


def support_height_at(cells: dict[int, set[tuple[int, int]]], cell_x: int, cell_z: int) -> float:
    """Highest generated support level (in cells) occupying any voxel of this map cell."""
    best = 0
    for level, voxels in cells.items():
        for vx in range(cell_x * VOXELS_PER_CELL, (cell_x + 1) * VOXELS_PER_CELL):
            for vz in range(cell_z * VOXELS_PER_CELL, (cell_z + 1) * VOXELS_PER_CELL):
                if (vx, vz) in voxels:
                    best = max(best, level)
                    break
    return best / VOXELS_PER_CELL


def vine_runs(vine_cells: set[tuple[int, int]]) -> tuple[list[list[tuple[int, int]]], int]:
    """Split vine cells into straight axis-aligned runs; returns (runs, skipped non-linear cells)."""
    runs = []
    skipped = 0
    remaining = set(vine_cells)
    while remaining:
        seed = min(remaining)
        remaining.remove(seed)
        component = {seed}
        frontier = [seed]
        while frontier:
            x, z = frontier.pop()
            for neighbour in ((x - 1, z), (x + 1, z), (x, z - 1), (x, z + 1)):
                if neighbour in remaining:
                    remaining.remove(neighbour)
                    component.add(neighbour)
                    frontier.append(neighbour)
        xs = sorted({x for x, _ in component})
        zs = sorted({z for _, z in component})
        if len(xs) == 1 or len(zs) == 1:
            runs.append(sorted(component))
        else:
            skipped += len(component)
    return runs, skipped


def load_committed_climbs(directory: pathlib.Path) -> list[tuple[float, float, float, float, float, float]]:
    """Committed room-overlay climbs, converted to map-space guest segments (x0 z0 x1 z1 bottom top)."""
    committed = []
    for path in sorted(directory.glob("*-*-*.terrain")):
        parts = [int(part, 16) for part in path.stem.split("-")]
        origin_x, origin_z = parts[1] * 10, parts[2] * 8
        for raw in path.read_text(encoding="utf-8").splitlines():
            body = raw.split("#", 1)[0].split()
            if not body or body[0] != "climb":
                continue
            values = [float(v) for v in body[1:]]
            if len(values) != 11:
                raise ValueError(f"{path}: climb needs 11 numbers")
            committed.append((values[0] + origin_x, values[1] + origin_z, values[2] + origin_x,
                              values[3] + origin_z, values[8], values[9]))
    return committed


def terrain_coordinates(path: pathlib.Path) -> tuple[int, int, int]:
    parts = path.stem.split("-")
    if len(parts) != 3:
        raise ValueError(f"{path}: expected MM-XX-YY terrain filename")
    return tuple(int(part, 16) for part in parts)


def exact_topology_rooms(directory: pathlib.Path, map_index: int) -> set[tuple[int, int]]:
    """Rooms whose eight level rows are the complete authored topology authority."""
    result = set()
    for path in directory.glob("*-*-*.terrain"):
        file_map, room_x, room_y = terrain_coordinates(path)
        if file_map != map_index:
            continue
        rows = sum(raw.split("#", 1)[0].strip().startswith("level-row ")
                   for raw in path.read_text(encoding="utf-8").splitlines())
        if rows == 0:
            continue
        if rows != 8:
            raise ValueError(f"{path}: expected 8 level-row records, found {rows}")
        result.add((room_x, room_y))
    return result


def derive_vine_climbs(vine_cells: set[tuple[int, int]], cells: dict[int, set[tuple[int, int]]],
                       calibrated_rooms: set[tuple[int, int]],
                       committed: list[tuple[float, float, float, float, float, float]]) \
        -> tuple[list[str], dict[str, int]]:
    """Turn straight vine runs into map-space climb directives.

    A climb is emitted when the run's high (north) end stands on generated support above its low
    (south) end, mirroring the committed links' contract: guest path down the run's centre, world
    path collapsed onto the same cliff plane, elevation interpolated between the two end levels.
    Rooms that own committed climb overlays are calibration-only: their hand-authored links are the
    oracle this derivation is scored against, and emitting there would double-cover the vine.
    """
    stats = {"runs": 0, "emitted": 0, "flat": 0, "calibration": 0, "skipped_nonlinear": 0}
    lines = []
    runs, stats["skipped_nonlinear"] = vine_runs(vine_cells)
    for run in runs:
        stats["runs"] += 1
        # A run is calibrated away if ANY room it crosses owns a committed climb overlay: emitting
        # there would double-cover a vine whose hand-authored link is the derivation's oracle.
        xs = {x for x, _ in run}
        zs = {z for _, z in run}
        touched = {(x // 10, z // 8) for x in range(min(xs), max(xs) + 1) for z in range(min(zs), max(zs) + 1)}
        vertical = len(xs) == 1
        south_end = (max(run, key=lambda c: c[1]) if vertical else min(run, key=lambda c: c[0]))
        north_end = (min(run, key=lambda c: c[1]) if vertical else max(run, key=lambda c: c[0]))
        bottom = support_height_at(cells, *south_end)
        top = support_height_at(cells, *north_end)
        if top < bottom:
            # Keep the elevation span positive and let the guest path run from the supported end.
            south_end, north_end = north_end, south_end
            bottom, top = top, bottom
        if touched & calibrated_rooms:
            stats["calibration"] += 1
            # Score the derivation against the hand-authored oracle instead of just skipping.
            if top > bottom:
                d = (south_end[0] + 0.5, south_end[1] + 0.5, north_end[0] + 0.5, north_end[1] + 0.5, bottom, top)
                matched = any(all(abs(a - b) <= 0.75 for a, b in zip(d, c)) for c in committed)
                stats["calibration_matched" if matched else "calibration_unmatched"] = \
                    stats.get("calibration_matched" if matched else "calibration_unmatched", 0) + 1
            continue
        if top <= bottom:
            stats["flat"] += 1
            continue
        gx0, gz0 = south_end[0] + 0.5, south_end[1] + 0.5
        gx1, gz1 = north_end[0] + 0.5, north_end[1] + 0.5
        lines.append(f"climb {gx0:g} {gz0:g}  {gx1:g} {gz1:g}  {gx0:g} {gz0:g}  {gx1:g} {gz1:g}  "
                     f"{bottom:g} {top:g}  0.34")
        stats["emitted"] += 1
    return lines, stats


def load_mpk_module(aom_repo: pathlib.Path):
    asset_tools = aom_repo / "tools" / "asset"
    module_path = asset_tools / "mpk.py"
    if not module_path.is_file():
        raise ValueError(f"AoM MPK reader not found at {module_path}")
    sys.path.insert(0, str(asset_tools))
    spec = importlib.util.spec_from_file_location("aom_mpk", module_path)
    if spec is None or spec.loader is None:
        raise ValueError(f"cannot import AoM MPK reader at {module_path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_collision_triangles(aom_repo: pathlib.Path, archive: pathlib.Path) \
        -> tuple[list[Triangle], int, int, int]:
    mpk = load_mpk_module(aom_repo)
    triangles = []
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches, width, height = map_entries(entries, 0, "scol")
        for _, _, offset, compressed, unpacked in matches:
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            triangles.extend(parse_scol(data))
    return triangles, entry_count, width, height


def generate(aom_repo: pathlib.Path, archive: pathlib.Path, rom: pathlib.Path, seed: pathlib.Path,
             class_def: pathlib.Path, output: pathlib.Path, scope: str, geometry: str) -> None:
    if geometry == "visual":
        meshes, entry_count, (aom_width, aom_height) = extract_visual_meshes(archive, aom_repo, 0)
        triangles = [Triangle(mesh.vertices[a], mesh.vertices[b], mesh.vertices[c], 1)
                     for mesh in meshes for a, b, c in mesh.faces]
        matches = meshes
    else:
        triangles, entry_count, aom_width, aom_height = load_collision_triangles(aom_repo, archive)
        matches = [None] * (aom_width * aom_height)
    if aom_width != ROOMS_W or aom_height < ROOMS_H:
        raise ValueError(f"AoM M0000 {geometry} grid is {aom_width}x{aom_height}, expected at least "
                         f"{ROOMS_W}x{ROOMS_H}")

    stats = CollisionStats()
    collision_cells = rasterize_floor_triangles(triangles, stats)
    visual_unmatched = 0
    if geometry == "visual":
        collision_triangles, _, collision_width, collision_height = load_collision_triangles(aom_repo, archive)
        if (collision_width, collision_height) != (aom_width, aom_height):
            raise ValueError("AoM visual and collision grids have different dimensions")
        collision_reference = rasterize_floor_triangles(collision_triangles)
        visual_before = sum(len(cells) for cells in collision_cells.values())
        collision_cells = {
            level: cells & collision_reference.get(level, set())
            for level, cells in collision_cells.items()
            if cells & collision_reference.get(level, set())
        }
        visual_unmatched = visual_before - sum(len(cells) for cells in collision_cells.values())
    collision_cells, projection_clipped, projection_occluded = project_visible_world_to_source(collision_cells)
    anchors, evidence_rooms, evidence_cells, cliff_metatiles, vine_cells, wall_cells = load_ffa_anchors(rom, class_def)
    if scope == "evidenced":
        wall_voxels = {
            (cx * VOXELS_PER_CELL + vx, cz * VOXELS_PER_CELL + vz)
            for cx, cz in wall_cells
            for vx in range(VOXELS_PER_CELL)
            for vz in range(VOXELS_PER_CELL)
        }
        collision_cells = {
            level: cells - wall_voxels for level, cells in collision_cells.items() if cells - wall_voxels
        }
        collision_cells, kept_components, rejected_components = retain_anchored_components(collision_cells, anchors)
        collision_cells, rejected_room_voxels = retain_evidenced_rooms(collision_cells, evidence_rooms)
    elif scope == "full":
        kept_components = rejected_components = rejected_room_voxels = 0
    else:
        raise ValueError(f"unknown terrain scope: {scope}")
    # Collision floors cannot replace a complete FFA-authored room: they include hidden traversal
    # layers. Visual floors have already been intersected with collision at the same level and are
    # allowed to supersede the old room-sized approximation while its named supports remain seeded
    # for facade/climb ownership.
    authored_rooms = exact_topology_rooms(seed.parent, 0x00) if geometry == "collision" else set()
    collision_cells, authored_room_voxels = exclude_rooms(collision_cells, authored_rooms)
    seed_lines, seed_cells = parse_seed_supports(seed)
    generated_cells = subtract_occupied(collision_cells, seed_cells)
    rectangles = pack_supports(generated_cells)

    # Vine climbs are DIAGNOSED, not emitted: the calibration against the hand-authored (7,5)/(7,6)
    # links shows the mount/dismount levels are underdetermined by art runs plus static supports
    # (stacked supports put two real levels on one cell), so auto-emitted links contradict the
    # gameplay oracle. Climb links stay committed room overlays; map-space climbs remain available
    # to authors in MM-map.terrain.
    calibrated_rooms = {(room_x, room_y)
                        for name in seed.parent.glob("*-*-*.terrain")
                        for file_map, room_x, room_y in (terrain_coordinates(name),)
                        if file_map == 0x00}
    committed = load_committed_climbs(seed.parent)
    climb_lines, climb_stats = derive_vine_climbs(vine_cells, collision_cells, calibrated_rooms, committed)
    if rectangle_cells(rectangles) != generated_cells:
        raise RuntimeError("rectangle packing changed the occupied voxel set")
    if not collision_cells or not rectangles or stats.accepted == 0 or stats.slopes == 0:
        raise RuntimeError("collision census did not exercise both flat floors and slopes")

    lines = [
        "# GENERATED PRIVATE CACHE — do not commit.",
        f"# Source: user-supplied Adventures of Mana M0000 {geometry} geometry; reference-only.",
        f"# Scope: {scope}; all AoM map cells are decoded before the canonical FFA crop is applied.",
        "# Coordinates: FFA source picture; runtime restores world_z=source_z+level.",
        "# Resolution: four terrain voxels per FFA metatile cell. Committed exact supports are seeded",
        "# first so their names remain stable for the FFA-authored facade and climb overlays.",
        "",
        *seed_lines,
        "",
        *format_supports(rectangles),
        "",
    ]
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(output.suffix + ".new")
    temporary.write_text("\n".join(lines), encoding="utf-8")
    os.replace(temporary, output)

    occupied = sum(len(cells) for cells in collision_cells.values())
    generated = sum(len(cells) for cells in generated_cells.values())
    levels = ",".join(f"{level / 4:g}" for level in sorted(collision_cells))
    print(f"archive entries: {entry_count} scanned, {len(matches)}/{aom_width * aom_height} M0000 rooms "
          f"matched and decoded ({aom_width}x{aom_height}); raster crop is FFA's 16x16 world")
    print(f"{geometry} triangles: {stats.triangles} examined, {stats.floor_mask} floor candidates, "
          f"{stats.horizontal} horizontal, {stats.slopes} slopes, {stats.accepted} rasterized")
    print(f"quantization: {stats.quantized_samples} samples moved to the 1/4-cell voxel grid, "
          f"maximum error {stats.max_quantization_error:.6f} cell; "
          f"{stats.rejected_nonpositive} non-positive triangles omitted")
    print(f"source projection: {projection_clipped} world voxel(s) outside the FFA source picture, "
          f"{projection_occluded} hidden/lower projected voxel(s) removed")
    if geometry == "visual":
        print(f"terrain intersection: {visual_unmatched} visual floor voxel(s) without collision at the same "
              "quarter-cell level rejected")
    if scope == "evidenced":
        print(f"FFA evidence: {cliff_metatiles} cliff metatiles + vine $0b, {evidence_cells} map cells; "
              f"{kept_components} collision components retained, {rejected_components} unrelated components "
              f"rejected, {rejected_room_voxels} partial voxels removed from rooms with no facade evidence")
    else:
        print(f"FFA evidence census: {cliff_metatiles} cliff metatiles + vine $0b, {evidence_cells} map cells; "
              "full scope retains collision independently of that art census")
    print(f"overrides: {authored_room_voxels} collision voxels replaced in {len(authored_rooms)} exact authored rooms")
    print(f"topology: levels [{levels}], {occupied} occupied voxels, {generated} generated after seeds, "
          f"{len(seed_lines)} exact + {len(rectangles)} packed supports")
    print(f"vine climbs: {climb_stats['runs']} straight run(s) from {len(vine_cells)} vine cell(s), "
          f"{climb_stats['emitted']} derivable, {climb_stats['flat']} without an elevation span, "
          f"{climb_stats['calibration']} on committed-overlay vines "
          f"({climb_stats.get('calibration_matched', 0)} match the hand-authored oracle within 0.75 cell, "
          f"{climb_stats.get('calibration_unmatched', 0)} differ), "
          f"{climb_stats['skipped_nonlinear']} cell(s) in non-linear runs skipped; "
          f"links stay authored overlays (stacked supports underdetermine mount/dismount levels)")
    print(f"wrote {output}; geometry={geometry}, scope={scope}, registered AoM/30 at identity X/Z and clipped its "
          "appended south row")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM tooling checkout (or set AOM_REPO); used only while generating")
    parser.add_argument("--archive", type=pathlib.Path,
                        help="AoM sk1.mpk (default: <aom-repo>/scratch/raw/assets/sk1/sk1.mpk)")
    parser.add_argument("--rom", type=pathlib.Path,
                        help="base FFA ROM (or set FFA_ROM); supplies evidence census and exact overrides")
    parser.add_argument("--seed", type=pathlib.Path,
                        default=PROJECT_ROOT / "data" / "diorama" / "terrain" / "00-map.terrain")
    parser.add_argument("--output", type=pathlib.Path,
                        default=PROJECT_ROOT / "scratch" / "raw" / "aom-map-00-support-diagnostic.terrain")
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src" / "world" / "outdoor_metatile_classes.def")
    parser.add_argument("--scope", choices=("full", "evidenced"), default="full",
                        help="retain the full registered AoM terrain or only FFA-facade-evidenced components")
    parser.add_argument("--geometry", choices=("visual", "collision"), default="visual",
                        help="derive visible terrain from SMDL (default); collision is diagnostic-only")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        accepted, rejected = selftest()
        cliff_tiles = load_cliff_metatiles(args.class_def)
        if not {0x34, 0x51, 0x52, 0x64} <= cliff_tiles or 0x37 in cliff_tiles:
            raise AssertionError("shared outdoor class table did not distinguish cliffs from trees")
        # A vertical vine run whose north end stands on a level-2 support emits one climb with the
        # support's elevation span; the same run with no support underneath is counted flat.
        supported = {8: {(x, z) for x in range(20, 24) for z in range(16, 20)}}  # under cell (5,4)
        lines, stats = derive_vine_climbs({(5, 5), (5, 4)}, supported, set(), [])
        assert lines == ["climb 5.5 5.5  5.5 4.5  5.5 5.5  5.5 4.5  0 2  0.34"], lines
        flat_lines, flat_stats = derive_vine_climbs({(5, 5), (5, 4)}, {}, set(), [])
        assert not flat_lines and flat_stats["flat"] == 1, flat_stats
        cal_lines, cal_stats = derive_vine_climbs({(5, 5)}, supported, {(0, 0)}, [])
        assert not cal_lines and cal_stats["calibration"] == 1, cal_stats
        nonlinear, skipped = vine_runs({(5, 5), (5, 4), (6, 4)})
        assert nonlinear == [] and skipped == 3, (nonlinear, skipped)
        straight, straight_skipped = vine_runs({(5, 5), (5, 4), (5, 3)})
        assert straight_skipped == 0 and len(straight) == 1 and straight[0] == [(5, 3), (5, 4), (5, 5)], straight
        # A calibrated run whose derived link equals the committed oracle counts as matched. A
        # single-cell run has no elevation span and is scored as neither match nor mismatch.
        match_lines, match_stats = derive_vine_climbs({(5, 5), (5, 4)}, supported, {(0, 0)},
                                                      [(5.5, 5.5, 5.5, 4.5, 0.0, 2.0)])
        assert not match_lines and match_stats.get("calibration_matched") == 1, match_stats
        miss_lines, miss_stats = derive_vine_climbs({(5, 5), (5, 4)}, supported, {(0, 0)},
                                                    [(9.5, 5.5, 9.5, 4.5, 0.0, 2.0)])
        assert miss_stats.get("calibration_unmatched") == 1, miss_stats
        lone_lines, lone_stats = derive_vine_climbs({(5, 5)}, supported, {(0, 0)}, [])
        assert lone_stats.get("calibration_matched") is None and lone_stats["calibration"] == 1, lone_stats
        print(f"terrain topology selftest: {accepted} accepted and {rejected} rejected triangles; "
              f"support packing and the FFA evidence gate preserved their exact voxel sets; "
              f"vine derivation emitted {len(lines)} climb, counted {flat_stats['flat']} flat and "
              f"{cal_stats['calibration']} calibration-only; {len(cliff_tiles)} shared cliff metatiles parsed")
        return 0

    aom_repo = args.aom_repo or (pathlib.Path(os.environ["AOM_REPO"]) if "AOM_REPO" in os.environ else None)
    if aom_repo is None:
        parser.error("--aom-repo or AOM_REPO is required; generated nothing")
    archive = args.archive or aom_repo / "scratch" / "raw" / "assets" / "sk1" / "sk1.mpk"
    if not archive.is_file():
        parser.error(f"AoM archive does not exist: {archive}; generated nothing")
    rom = args.rom or (pathlib.Path(os.environ["FFA_ROM"]) if "FFA_ROM" in os.environ else None)
    if rom is None or not rom.is_file():
        parser.error("--rom or FFA_ROM must name the base FFA ROM; generated nothing")
    try:
        legacy_runtime_output = PROJECT_ROOT / "data" / "generated" / "terrain" / "00-map.terrain"
        ffa_runtime_root = PROJECT_ROOT / "data" / "generated" / "ffa-terrain"
        output = args.output.resolve()
        if output == legacy_runtime_output.resolve() or output.is_relative_to(ffa_runtime_root.resolve()):
            raise ValueError("Vita-derived floors are reference data and cannot be installed as product terrain; "
                             "runtime geometry must derive only from FFA inputs")
        generate(aom_repo, archive, rom, args.seed, args.class_def, args.output, args.scope, args.geometry)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: {exc}; generated nothing", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
