#!/usr/bin/env python3
"""Generate map-$00 voxel supports from AoM collision as an OFFLINE authoring operation.

AoM is not a runtime dependency.  This tool reads a user-supplied AoM checkout/archive and writes
only ``data/generated/terrain/00-map.terrain``, which is private and gitignored.  The executable
loads that cache when present and otherwise uses the smaller committed topology.
"""
from __future__ import annotations

import argparse
import importlib.util
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from terrain_topology import (CollisionStats, format_supports, pack_supports, parse_scol,  # noqa: E402
                              parse_seed_supports, rasterize_floor_triangles, rectangle_cells,
                              retain_anchored_components, retain_evidenced_rooms, selftest,
                              subtract_occupied, VOXELS_PER_CELL)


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
        -> tuple[set[tuple[int, int]], set[tuple[int, int]], int, int]:
    extract_dir = pathlib.Path(__file__).resolve().parent / "extract"
    sys.path.insert(0, str(extract_dir))
    from ffa_rom import Rom, decode_room_tiles, read_map_headers, read_map_rooms, room_tile_stream

    rom = Rom(rom_path.read_bytes())
    header = read_map_headers(rom)[0]
    rooms = read_map_rooms(rom, header)
    if rooms.width != ROOMS_W or rooms.height != ROOMS_H or rooms.encoding != 0:
        raise ValueError(f"FFA map $00 is {rooms.width}x{rooms.height} encoding {rooms.encoding}, expected 16x16 RLE")
    cliff_tiles = load_cliff_metatiles(class_def)
    evidence_tiles = cliff_tiles | {0x0b}  # climb-vine art marks a traversable cliff face
    anchors = set()
    evidence_rooms = set()
    evidence_cells = 0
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
                # AoM caps meet the FFA wall picture on either side of its one-cell footprint. A
                # one-cell halo connects the cap component without admitting unrelated room data.
                for z in range((cell_z - 1) * VOXELS_PER_CELL, (cell_z + 2) * VOXELS_PER_CELL):
                    for x in range((cell_x - 1) * VOXELS_PER_CELL, (cell_x + 2) * VOXELS_PER_CELL):
                        if x >= 0 and z >= 0:
                            anchors.add((x, z))
    return anchors, evidence_rooms, evidence_cells, len(cliff_tiles)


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


def generate(aom_repo: pathlib.Path, archive: pathlib.Path, rom: pathlib.Path, seed: pathlib.Path,
             class_def: pathlib.Path, output: pathlib.Path) -> None:
    mpk = load_mpk_module(aom_repo)
    expected = {f"sk1/M0000_{x:02d}_{y:02d}.scol" for x in range(ROOMS_W) for y in range(ROOMS_H)}
    triangles = []
    with archive.open("rb") as source:
        entry_count, directory_size, data_offset = mpk.read_header(source)
        entries = mpk.read_directory(source, entry_count, directory_size)
        matches = {entry[0]: entry for entry in entries if entry[0] in expected}
        missing = sorted(expected - matches.keys())
        if missing:
            raise ValueError(f"scanned {entry_count} archive entries; matched {len(matches)}/256 M0000 rooms; "
                             f"first missing: {missing[0]}")
        for name in sorted(matches):
            _, _, offset, compressed, unpacked = matches[name]
            data = mpk.extract_one(source, data_offset, offset, compressed, unpacked)
            triangles.extend(parse_scol(data))

    stats = CollisionStats()
    collision_cells = rasterize_floor_triangles(triangles, stats)
    anchors, evidence_rooms, evidence_cells, cliff_metatiles = load_ffa_anchors(rom, class_def)
    collision_cells, kept_components, rejected_components = retain_anchored_components(collision_cells, anchors)
    collision_cells, rejected_room_voxels = retain_evidenced_rooms(collision_cells, evidence_rooms)
    seed_lines, seed_cells = parse_seed_supports(seed)
    generated_cells = subtract_occupied(collision_cells, seed_cells)
    rectangles = pack_supports(generated_cells)
    if rectangle_cells(rectangles) != generated_cells:
        raise RuntimeError("rectangle packing changed the occupied voxel set")
    if not collision_cells or not rectangles or stats.accepted == 0 or stats.slopes == 0:
        raise RuntimeError("collision census did not exercise both flat floors and slopes")

    lines = [
        "# GENERATED PRIVATE CACHE — do not commit.",
        "# Source: user-supplied Adventures of Mana M0000 collision; runtime reads only this text.",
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
    print(f"archive entries: {entry_count} scanned, 256/256 M0000 rooms matched and decoded")
    print(f"collision triangles: {stats.triangles} examined, {stats.floor_mask} floor-mask, "
          f"{stats.horizontal} horizontal, {stats.slopes} slopes, {stats.accepted} rasterized")
    print(f"quantization: {stats.quantized_samples} samples moved to the 1/4-cell voxel grid, "
          f"maximum error {stats.max_quantization_error:.6f} cell; "
          f"{stats.rejected_nonpositive} non-positive triangles omitted")
    print(f"FFA evidence: {cliff_metatiles} cliff metatiles + vine $0b, {evidence_cells} map cells; "
          f"{kept_components} collision components retained, {rejected_components} unrelated components rejected, "
          f"{rejected_room_voxels} partial voxels removed from rooms with no facade evidence")
    print(f"topology: levels [{levels}], {occupied} occupied voxels, {generated} generated after seeds, "
          f"{len(seed_lines)} exact + {len(rectangles)} packed supports")
    print(f"wrote {output}; scanned all 16x16 FFA map-$00 rooms and emitted only FFA-evidenced terrain")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--aom-repo", type=pathlib.Path,
                        help="AoM tooling checkout (or set AOM_REPO); used only while generating")
    parser.add_argument("--archive", type=pathlib.Path,
                        help="AoM sk1.mpk (default: <aom-repo>/scratch/raw/assets/sk1/sk1.mpk)")
    parser.add_argument("--rom", type=pathlib.Path,
                        help="base FFA ROM (or set FFA_ROM); used to gate collision against cliff/vine evidence")
    parser.add_argument("--seed", type=pathlib.Path,
                        default=PROJECT_ROOT / "data" / "diorama" / "terrain" / "00-map.terrain")
    parser.add_argument("--output", type=pathlib.Path,
                        default=PROJECT_ROOT / "data" / "generated" / "terrain" / "00-map.terrain")
    parser.add_argument("--class-def", type=pathlib.Path,
                        default=PROJECT_ROOT / "src" / "world" / "outdoor_metatile_classes.def")
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        accepted, rejected = selftest()
        cliff_tiles = load_cliff_metatiles(args.class_def)
        if 0x51 not in cliff_tiles or 0x52 not in cliff_tiles or 0x37 in cliff_tiles:
            raise AssertionError("shared outdoor class table did not distinguish cliffs from trees")
        print(f"terrain topology selftest: {accepted} accepted and {rejected} rejected triangles; "
              f"support packing and the FFA evidence gate preserved their exact voxel sets; "
              f"{len(cliff_tiles)} shared cliff metatiles parsed")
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
        generate(aom_repo, archive, rom, args.seed, args.class_def, args.output)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: {exc}; generated nothing", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
