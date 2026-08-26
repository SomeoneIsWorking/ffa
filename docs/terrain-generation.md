# Whole-map terrain generation

Map `$00` terrain can be authored in one offline pass:

```sh
AOM_REPO=/path/to/adventuresofmana \
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_world_terrain.py
```

The tool reads only the 256 `M0000_XX_YY.scol` entries from the user-supplied AoM `sk1.mpk` and
writes `data/generated/terrain/00-map.terrain`. `data/generated/` is gitignored. No AoM mesh,
archive, texture, parser, or path is committed or accessed during normal play. When the generated
map file exists, `SceneAssets` loads its map-space supports and overlays the committed
`data/diorama/terrain/MM-XX-YY.terrain` FFA art/climb files. Without the cache, the runtime falls
back to the eight committed supports.

## Authority and filtering

AoM supplies sampled X/Z floor coverage and Y elevation, not permission to reshape FFA. The
generator decodes all 16×16 FFA map `$00` rooms from the base ROM and retains collision only in
rooms carrying an FFA cliff-family or climb-vine cell. Connected collision that never reaches that
evidence is rejected, as is all partial remake geometry in a room with no FFA facade evidence. This
gate prevents AoM-only buildings and ledges from appearing in FFA and guarantees that every emitted
wall can use real local FFA cliff/vine art.

A room file with all eight `level-row` records is a complete FFA-authored topology override, not a
hint to blend with the remake. The generator removes every AoM collision voxel in those rooms before
packing, then seeds the named committed supports. This matters where the remake re-authored a room's
plan: map `$00` room `(7,4)` is three disconnected FFA platforms, while AoM `M0000_07_04` contains a
broad level-11 surface. Keeping both produced floating duplicate caps and towers.

`src/world/outdoor_metatile_classes.def` is the one cliff-family mapping used by both the runtime
classifier and generator. Do not copy its tile list into another tool.

FFA does not have an explicit height field, and 2026-08-25 measurement (claim C090) closed the
hoped-for static fallback: attribute words carry no elevation signal, the overworld is one connected
non-cliff surface so region labelling is undefined, cliff wall metatiles do not encode drop
magnitude, and plain ground tiles bridge 1-3 level steps unmarked. Cliff runs give wall direction,
never magnitude. AoM is therefore not merely the selected oracle for map $00 — for absolute terrain
levels it is the only evidenced static source, and only where its layout registers to FFA's grids
(the overworld; claim C089). Any other map's terrain levels are AUTHORED presentation, like the eight
committed supports were, and must be marked as such. Source import is kept separate from voxel
packing so a future evidenced source can replace it without changing the runtime format.

## Voxel conversion and invariants

- SCol triangles are accepted only through AoM's evidenced GetFloor mask and nonzero X/Z area.
- Floors and ramps are sampled at the renderer's 1/4-cell terrain-voxel centres. Y is quantized to
  the same 1/4-cell grid, with the maximum error reported.
- The eight exact committed supports seed the output and retain their stable names for existing
  facade/climb overlays. Generated collision does not replace those records.
- Seed subtraction is level-specific because stacked supports at one X/Z position are real. Complete
  eight-row room overrides, rather than a broad vertical-column subtraction, own whole-room replacement.
- Room-local simple components become one clockwise support. Cross-room components are packed into
  rectangles that may span room boundaries, because clipping one large concave polygon can produce
  two disconnected islands in a room and the runtime format intentionally refuses that ambiguity.
- Packing is checked by rasterizing the result and requiring the exact occupied voxel set.
- The C++ loader clips every map-space support, validates reversed equal seam edges, and rejects the
  complete generated topology on any mismatch.

The generator prints denominators for archive entries, rooms, triangles, quantization, FFA evidence,
retained/rejected components, authored-room replacements, occupied voxels, levels, and emitted
supports. `--selftest` exercises accepted floor, rejected mask, ramp quantization, lossless packing,
cross-room anchoring, legitimate stacked levels, exact-room replacement, and the negative
no-evidence-room path without requiring either game.

The current generator automates contour geometry and closure texturing. Exact vine traversal links
remain committed room overlays; inventing a generic climb path from collision would change gameplay
projection semantics rather than merely automate the visible contour.

At runtime, generated closure edges use the nearest eligible live FFA cliff/vine metatile when their
named wall tile is absent. `terrain_wall_geometry` repeats that 16-pixel picture at a fixed one-cell
scale in X/Z and Y and clips fractional tails. The generated support's edge length therefore changes
the number of repeats, not the size of the artwork or the authored contour. Authored facade strips
remain a separate fitted-art path because their source column count is part of the room overlay.
