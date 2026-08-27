# World geometry and terrain diagnostics

## Shipping contract

The product world preserves the complete decoded FFA tilemap and derives one connected ordinal
plateau embedding for outdoor map `$00`. FFA provides a projected cliff picture, not metric height:
treating every pictured cliff row as one elevation made giant occluding walls, disconnected grassy
platforms, and clear holes. Flattening every cell then erased the cliffs entirely.

`SceneAssets` loads FFA room scenes, independently authored voxel models, and a `CliffEmbedding`
derived directly from all 256 decoded map-$00 rooms. It deliberately does not load `TerrainLayout`,
`data/generated/ffa-terrain/`, committed `.terrain` overlays, or Vita data. `run.sh` does not
generate terrain before play.

Shipping ownership is split by responsibility:

- `outdoor_terrain` owns the shared metatile classifier and explicit source slope IDs;
- `cliff_embedding` labels horizontal regions across the whole map and derives an acyclic
  upper/lower partial order;
- minimal integer rank supplies plateau height; pictured facade depth is diagnostic only;
- every complete cliff/vine run becomes one long source-textured interpolation between ranks;
- `room_patterns` samples those shared surfaces and places reusable tree/bush/barrel/fence models;
- cliff shadows remain source art rather than being replaced by generic grass.

The solver refuses directed cycles and any horizontal component without a descending path to the
world base instead of inventing an elevation. Room `(7,4)` remains the visual regression: its
corrected 25-chunk render preserves the three grass shapes, vine routes, and enclosing rock field,
with long inclines rather than repeated walls or flat caps.

On the supported ROM, 293 of 5,384 classified cliff/vine/slope picture cells have direct facade
ownership and receive a profile. The remaining cells stay at their transition component's lowest
adjacent plateau. Extending ownership through diagonal adjacency was tested and rejected: it raised
the count to 382 but visibly created tall side slabs and a rectangular hole in `(7,4)` (issue 84).
Diagonal contact can constrain ordering without proving that the whole column is one facade.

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
`render_aom_connected_map.py` remain distrusted because they can mosaic mutually exclusive AoM room
states or compare unregistered full worlds. The scoped runtime comparison is:

```sh
python3 tools/compare_runtime_aom.py \
  --source scratch/screenshots/ffa-source-07-04.png \
  --runtime scratch/screenshots/ffa-runtime-07-04.png \
  --archive /path/to/sk1.mpk --aom-repo /path/to/adventuresofmana \
  --map 0 --center 7,4 --radius 2
```

Its panels are trusted FFA source art, an actual product-renderer PNG, and exactly one named AoM
active-room SMDL. The tool rejects zero or duplicate active-room matches and never exports reference
geometry. Its output may disprove a reconstruction but cannot automatically score layouts that lack
semantic correspondence.

## Visual acceptance

Tests verify ownership and invariants; screenshots decide whether the presentation is acceptable.
For a static connected-world comparison:

```sh
./build-clang/ffa --rom-room 00:7,4 \
  --diorama scratch/screenshots/ffa-plateau-order-07-04.png \
  --dx --camera 52,15.4,40 --fx none

./build-clang/ffa --rom-room 00:7,4 \
  --diorama scratch/screenshots/ffa-plateau-order-top-07-04.png \
  --dx --camera 90,60,10 --fx none
```

The render must report 25/25 streamed chunks, 15 horizontal components, 22 ordering relations,
ordinal levels 0..4, no `TerrainLayout` load, and no Vita input. The oblique view must have no
background holes, repeated wall cards, or support towers. The top-down view must still read as the
FFA room. A green verifier cannot overrule a rejected runtime screenshot.

## Invariants

- The FFA ROM is the shipping source of map cells, art, palettes, and collision semantics.
- Pictured cliff depth never becomes a metric height increment.
- Plateau ordering is solved once in map coordinates, never per room.
- A facade uses every pictured cliff cell while interpolating once between its endpoint ranks.
- Cycles and orphan plateaus fail load instead of receiving a guessed level.
- Exact `.scene` files may own landmarks; reusable terrain classes remain in
  `src/world/outdoor_metatile_classes.def`.
- Terrain hypotheses and Vita conversions stay under explicit diagnostic commands and `scratch/`.
- No copyrighted game bytes or extracted assets are committed.
