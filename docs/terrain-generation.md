# World geometry and terrain diagnostics

## Shipping contract

The product world is the complete decoded FFA tilemap on one connected level-zero plane. This is a
presentation decision forced by the source and by visual evidence: FFA provides a projected picture
of cliffs, not an absolute geographic height field. Treating projected cliff depth as height made
giant occluding walls, disconnected grassy platforms, and clear holes.

`SceneAssets` loads FFA room scenes and independently authored voxel models. It deliberately does
not load `TerrainLayout`, `data/generated/ffa-terrain/`, or committed `.terrain` overlays. `run.sh`
does not generate terrain before play.

`room_patterns` is the reusable shipping geometry owner:

- every decoded metatile remains visible on the map plane;
- trees, bushes, barrels, and fences select authored voxel models;
- a cliff or vine cell becomes a one-cell-high upright only at the first row of a contour;
- later rows of projected cliff depth remain flat source art;
- a contour crossing a room boundary reads the north-neighbour room through `RomData`;
- cliff shadows remain source art rather than being replaced by generic grass.

This keeps the Game Boy silhouette while adding shallow tile-scale form. Room `(7,4)` is the current
visual regression: the corrected 25-chunk render has three shallow contour objects and preserves its
three grass shapes, vine routes, and enclosing rock field. The rejected path authored 54/80 cells
into 20 repeated/tall wall objects.

## FFA contour diagnostic

The FFA-only contour solver remains useful because it measures what the source picture contains:

```sh
FFA_ROM=/path/to/base-ffa.gb python3 tools/generate_ffa_world_terrain.py
```

For map `$00` it decodes 256 rooms and 20,480 metatile cells, identifies 5,358 cliff/vine facade
cells, labels 15 horizontal components, and finds 22 directed descent candidates. The generator can
write complete `room-level-row` and `room-facade` records for all 256 room views. Those records are a
terrain hypothesis for offline inspection only; they are not runtime assets.

`TerrainLayoutLibrary` continues to parse, clip, and validate explicit support polygons, room rows,
facades, and climb links. Its positive and negative fixtures cover complete/partial room rows,
source-cell overlap, winding, support edges, room seams, and overlay replacement. This preserves a
trustworthy analysis instrument without confusing the instrument's output with the game world.

The measured source-picture relation `world_z = source_z + level` may be used inside that diagnostic
projection. It is not evidence that `level` is the product's geographic elevation. Claims C094,
C097, and C098 record the rejected promotion of that result into runtime terrain.

## Vita/AoM reference

Vita is an offline visual reference and falsifier only. No SMDL mesh, SCOL floor, material, texture,
collision, sampled height, or converted support may enter `SceneAssets` or a product cache.

The reference generator writes under `scratch/`:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_world_terrain.py \
  --archive "$AOM_VITA_ARCHIVE" --geometry visual --scope full
```

It refuses former runtime roots. `compare_world_geometry.py` and
`render_aom_connected_map.py` likewise produce comparison images only under `scratch/`. Their output
may disprove a reconstruction but may not fill missing FFA geometry.

## Visual acceptance

Tests verify ownership and invariants; screenshots decide whether the presentation is acceptable.
For a static connected-world comparison:

```sh
./build-clang/ffa --rom-room 00:7,4 \
  --diorama scratch/screenshots/ffa-shallow-contours-07-04.png \
  --dx --camera 52,15.4,40 --fx none

./build-clang/ffa --rom-room 00:7,4 \
  --diorama scratch/screenshots/ffa-shallow-contours-top-07-04.png \
  --dx --camera 90,60,10 --fx none
```

The render must report 25/25 streamed chunks, no terrain topology load, and no Vita input. The
oblique view must have no background holes or tall contour towers. The top-down view must still read
as the FFA room. A green verifier cannot overrule a rejected runtime screenshot.

## Invariants

- The FFA ROM is the shipping source of map cells, art, palettes, and collision semantics.
- Semantic voxel promotion never raises a horizontal map region.
- Pattern decisions crossing a room seam consult the decoded neighbour rather than resetting.
- Exact `.scene` files may own landmarks; reusable terrain classes remain in
  `src/world/outdoor_metatile_classes.def`.
- Terrain hypotheses and Vita conversions stay under explicit diagnostic commands and `scratch/`.
- No copyrighted game bytes or extracted assets are committed.
