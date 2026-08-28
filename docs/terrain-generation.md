# World geometry and terrain diagnostics

## Shipping contract

The product world preserves the complete decoded FFA tilemap and derives one connected plateau
topology for outdoor map `$00`. FFA provides a projected cliff picture, not metric height:
treating every pictured cliff row as one elevation made giant occluding walls, disconnected grassy
platforms, and clear holes. Flattening every cell then erased the cliffs entirely.

`SceneAssets` loads FFA room scenes, independently authored voxel models, and (for the embedded
enhanced renderer) a `CliffEmbedding` derived directly from all 256 decoded map-$00 rooms. The
native authored renderer disables that inferred geometry entirely. The graph supplies global
components and upper/lower order; `data/diorama/terrain/00.plateau-heights` supplies one authored metric height for
each of the 14 elevated components. Anchors are map-space FFA coordinates, not room overrides. Load
fails if an anchor is missing, duplicated, placed on a facade/base cell, or reverses any of the 22
FFA relations. `SceneAssets` deliberately does not load `TerrainLayout`, generated terrain, or Vita
data. `run.sh` does not generate terrain before play.

Shipping ownership is split by responsibility:

- `outdoor_terrain` owns the shared metatile classifier and explicit source slope IDs;
- `cliff_embedding` labels horizontal regions across the whole map and derives an acyclic
  upper/lower partial order;
- minimal integer rank proves the order; the validated authored table supplies metric plateau height;
- every complete cliff/vine run keeps one source-textured height profile between its calibrated endpoints;
- `world_z = source_z + height` unprojects that picture into flat shifted caps and steep cliff faces;
- east/south edge ownership closes every neighboring projected-profile disagreement once, including
  across streamed room boundaries;
- `room_patterns` samples those shared surfaces and places reusable tree/bush/barrel/fence models;
- cliff shadows remain source art rather than being replaced by generic grass.

The solver refuses directed cycles and any horizontal component without a descending path to the
world base instead of inventing an elevation. The coordinate-locked AoM measurement resolves all
15 components: collision covers 13 and visual geometry supplies the two collisionless caps. The 14
elevated authored heights span 2..9 FFA cells and match those medians 14/14. Room `(7,4)` remains a
visual regression: its corrected 25-chunk render preserves the three grass shapes, vine routes, and
enclosing rock field as horizontal caps over steep faces rather than long walkable ramps.

On the supported ROM, 293 of 5,384 classified cliff/vine/slope picture cells have direct facade
ownership and receive a profile. The remaining cells stay at their transition component's lowest
adjacent plateau. Unprojection exposes 319 shared edges where neighboring source profiles disagree;
each edge is closed exactly once with its local FFA art, so those discontinuities cannot become
clear holes. Extending facade ownership through nearest/diagonal adjacency was tested and rejected: it raised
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
facades, and climb links on the shared 1/16-cell voxel lattice. Its positive and negative fixtures cover complete/partial room rows,
source-cell overlap, winding, support edges, room seams, and overlay replacement. This preserves a
trustworthy analysis instrument without confusing the instrument's output with the game world.

The measured source-picture relation `world_z = source_z + level` may be used inside that diagnostic
projection. It is not evidence that `level` is the product's geographic elevation. Claims C094,
C097, and C098 record the rejected promotion of that result into runtime terrain.

## Vita/AoM reference and coordinate lock

Vita is an offline reference and falsifier only. No SMDL mesh, SCOL floor, material, texture,
collision, or converted support enters `SceneAssets` or a product cache. The small authored plateau
table records reviewed numeric proportions; runtime never opens an AoM file or generated conversion.

Before comparing morphology or heights, generate the exact correspondence atlas:

```sh
python3 tools/map_world_correspondence.py \
  --archive /path/to/sk1.mpk --aom-repo /path/to/adventuresofmana
```

Only FFA map `$00` `(x,y)` to AoM `M0000_xx_yy` is accepted. Every AoM room-state mesh is clipped to
the cell named by that state before selection. The full run retains 256/256 mappings; AoM's appended
south row 16 is outside FFA's canonical 16x16 crop. Its panels are FFA source art, AoM under FFA's
elevation projection, and AoM world plan, all under identical bounds and room grid lines.

The height validator uses the same mapping:

```sh
python3 tools/measure_aom_height_reference.py \
  --archive /path/to/sk1.mpk --aom-repo /path/to/adventuresofmana
```

It retains 344,528 quarter-cell collision samples inside their named rooms, rejects 406 outside,
samples 13/15 FFA components from collision, resolves 15/15 with exact visual fallback, and verifies
that all 14 elevated authored heights match the mapped medians. This is calibration evidence, not a
runtime dependency.

The older reference generator also writes under `scratch/`:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_world_terrain.py \
  --archive "$AOM_VITA_ARCHIVE" --geometry visual --scope full
```

It refuses former runtime roots. `compare_world_geometry.py` and the old full-world use of
`render_aom_connected_map.py` remain distrusted as runtime or numeric geometry oracles. The scoped
connected-world comparison is:

```sh
python3 tools/compare_runtime_aom.py \
  --source scratch/screenshots/ffa-source-07-05-r1.png \
  --runtime scratch/screenshots/ffa-runtime-07-05-r1.png \
  --archive /path/to/sk1.mpk --aom-repo /path/to/adventuresofmana \
  --map 0 --center 7,5 --radius 1
```

Its panels are trusted FFA source art, an actual product-renderer PNG, and a bounded connected AoM
room-state reference. It decodes the complete 16x17 map, clips each room state to its named cell, and
then selects exactly the requested neighborhood. This matters here: `M0000_07_04` contains the
northern island, while `_07_05` and `_07_06` contain the islands south of it. Selecting only `_07_04`
falsely reported a layout mismatch (distrusted I026). The corrected 3x3 comparison retains 9/9 cells
and 5,954 triangles (I027). It never exports reference geometry, and the composite is not one
simultaneous Vita framebuffer or an automatic numeric score.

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
ordinal levels 0..4, authored heights 0..9, 14 calibrated plateaus, 319 projected seam closures,
no `TerrainLayout` load, and no
Vita input. The oblique view must have no
background holes, long walkable cliff ramps, repeated wall cards, or support towers. The top-down view must still read as the
FFA room. A green verifier cannot overrule a rejected runtime screenshot.

## Invariants

- The FFA ROM is the shipping source of map cells, art, palettes, and collision semantics.
- Pictured cliff depth never becomes a metric height increment.
- Plateau ordering and authored metric heights are resolved once in map coordinates, never per room.
- A directly owned facade uses every pictured cliff cell while interpolating once between its endpoints,
  then unprojects the complete source strip into world Z.
- Neighboring projected profiles close their mismatched shared edge once; room streaming cannot reopen it.
- Actors, static props, and terrain consume the same source-to-world transform.
- Cycles and orphan plateaus fail load instead of receiving a guessed level.
- Missing, duplicate, base-cell, facade-cell, or order-reversing height anchors fail load.
- Exact `.scene` files may own landmarks; reusable terrain classes remain in
  `src/world/outdoor_metatile_classes.def`.
- AoM assets, sampled meshes, and generated conversions stay under explicit diagnostics and `scratch/`.
- No copyrighted game bytes or extracted assets are committed.
