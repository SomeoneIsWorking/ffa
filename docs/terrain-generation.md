# Whole-map terrain generation

Map `$00` has a measured AoM registration, but Vita is an offline reference only. Shipping geometry
comes exclusively from FFA ROM state, verified FFA collision behaviour, committed FFA terrain
topology, FFA tile art/palettes, and independently authored voxel models. No SMDL mesh, SCOL floor,
material, texture, or sampled height may be installed under `data/generated/` or loaded by
`SceneAssets`. The only generated runtime terrain root is the provenance-specific
`data/generated/ffa-terrain/`, derived from the player's FFA ROM.

The Vita floor/support generator writes diagnostic comparison data under `scratch/` only:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_world_terrain.py --archive "$AOM_VITA_ARCHIVE" --geometry visual --scope full
```

The Vita archive contains 272/272 M0000 collision cells in a complete 16×17 rectangle. The measured
registration is 30 AoM units per FFA metatile, with identical X/Z origin and orientation. AoM's
17th row is appended south; the rasterizer clips it to FFA's canonical 160×128-cell footprint. It
does not apply the tempting one-room Z offset: a 20,480-cell facade comparison scores identity at
0.740 balanced accuracy versus 0.593 for `Z+8`, and every FFA room row chooses the same-numbered AoM
row. The collision census rasterizes 18,408 floor/ramp triangles. The visual diagnostic additionally
requires an SMDL floor sample and collision floor to agree at the same quarter-cell level, then
inverse-projects visible samples into FFA source coordinates. Those denominators diagnose the input;
they do not certify support-box output as renderable terrain.

The generator writes `scratch/raw/aom-map-00-support-diagnostic.terrain`. No game content or
generated support text is committed. It refuses both the former shared
`data/generated/terrain/00-map.terrain` path and the FFA-owned runtime root: Vita data is not a
product input, and closing sampled floors into supports also invents walls. A normal launch never
opens an AoM archive, parser, or derived cache.

The FFA-only contour pass is the independent product-side instrument:

```sh
FFA_ROM=/path/to/base-ffa.gb python3 tools/generate_ffa_world_terrain.py
```

The default launcher runs this tool before play. It decodes all 256 connected FFA rooms, treats
cliff/vine cells as projected vertical facades, and measures 15 horizontal components, 22 directed
descent candidates, and 15/15 paths to the base. The three closed islands in room `(7,4)`
independently resolve to areas/levels 10/6, 6/4, and 4/5. The cache keeps 14 losslessly packed cap
polygons and, crucially, 230 original FFA facade cells in 90 room-local strips; those supports use
`closure=facades`, so absent wall art cannot turn them into generic boxes. The three exact authored
rooms replace another 57 facade cells and retain their stable support/climb names.

This remains partial world geometry, not a solved height table. Ramps, gates, and passages reconnect
most terraces to the 14,967-cell base component, and only 19 room chunks currently contain derived
support or facade geometry. The generator reports that denominator instead of claiming all 256 rooms
have proven elevation. Long direct wall runs remain tall in 3D because one FFA facade row is one
world-height cell; Vita may visually challenge that interpretation but cannot replace it.

## Authority and filtering

FFA supplies the source-picture projection, runtime art, collision behaviour, and local traversal
semantics. Vita supplies no runtime data. `--scope full` and `--scope evidenced` select diagnostic
reference comparisons only; their outputs may falsify an FFA reconstruction but cannot fill a gap
in it.

FFA's own cap projection is still measurable: a horizontal cap painted at source row `z` and
relative height `h` belongs at `world_z = z + h`. In room `(7,4)`, leaving z unchanged matched 0/20
cap cells within one AoM height unit; unprojecting by `+h` matched 12/20. The empirical remake fit is
slightly deformed, but no AoM-fitted coefficient is baked into the FFA rule.

A room file with all eight `level-row` records is the runtime's complete FFA-authored topology
authority. The generated map file retains the named committed supports so facade/climb references
remain stable, excludes those exact rooms from generated caps/facades, and adds `room-facade`
records only elsewhere. The contour solver remains the independent regression: room `(7,4)` derives
the same three areas and levels.

`src/world/outdoor_metatile_classes.def` is the one cliff-family mapping used by the runtime,
contour instrument, and generators. Baked shadows remain horizontal art; the ROM's `$0800`
attribute supplies the vine class. Do not copy either tile list into another tool.

FFA does not contain an explicit absolute height field. It does contain relative contour magnitude:
the facade depth between two horizontal components. Claim C090 was falsified by this distinction.
The base component is a presentation anchor at level zero, so adding a constant to every level would
produce the same topology. Maps beyond `$00` have not yet passed this contour solver and remain
unimplemented rather than silently authored.

## Full-world visual comparison

`compare_world_geometry.py` renders FFA and AoM collision with one orthographic isometric projection,
one scale, and one crop. It never independently auto-fits the two panels:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
python3 tools/compare_world_geometry.py \
  --archive "$AOM_VITA_ARCHIVE" --aom-repo "$AOM_REPO" \
  --ffa-terrain scratch/raw/aom-map-00-support-diagnostic.terrain
```

The tool writes private comparison/residual PNGs under `scratch/`, reports all room/mesh/triangle
denominators, and renders both sources through the exact same `View`. The old run repacked 145,224
occupied voxels into 16,995 preview rectangles. That result is retained only as negative evidence:
the shared camera establishes registration, but instrument I025 is distrusted for runtime acceptance
because its boxes hid the invented closure walls that dominate the real renderer.

`render_aom_connected_map.py` is an untextured seam-diagnostic mosaic and is distrusted for runtime
acceptance. AoM room meshes contain world coordinates but are mutually exclusive states: the AoM
room harness loaded only `M0000_07_04` for room `(7,4)`, while a spatially merged view also included
`M0000_07_03`'s overlapping Y=1020 plateau and recreated the giant columns/plane. The mosaic clips
each decoded room state to its nominal cell; the shipping private path keeps the whole selected room
mesh, matching AoM's ownership. Neither adds a room translation because SMDL vertices already
contain it.

## Voxel conversion and invariants

- Vita floor samples and FFA-only elevated metatiles share the renderer's four-voxels-per-cell grid.
  Vita slopes may occupy quarter levels; FFA contour levels are integral.
- The eight exact committed supports retain their stable names for existing facade/climb overlays.
  They are authored in FFA source-picture coordinates and explicitly restore
  `world_z = source_z + level`; cap art and guest ownership remain in source coordinates.
- Seed subtraction is level-specific because stacked supports at one X/Z position are real. Complete
  eight-row room overrides, rather than a broad vertical-column subtraction, own whole-room replacement.
- Room-local simple components become one clockwise support. Cross-room components are packed into
  rectangles that may span room boundaries, because clipping one large concave polygon can produce
  two disconnected islands in a room and the runtime format intentionally refuses that ambiguity.
- Packing is checked by rasterizing the result and requiring the exact occupied voxel set.
- The C++ loader clips every map-space support, validates reversed equal seam edges, rejects
  overlapping `room-facade` source rectangles, and keeps room-level visual closure policy separate
  from cross-room collision continuity.

The generators print denominators for decoded rooms/cells, collision/facade triangles, quantization,
authored-room replacements, occupied voxels, levels, and emitted supports. Their selftests exercise
the collision raster, contour graph, registration-independent packing, and climb refusal without
requiring either game.

The FFA generator automates static caps and source-owned facade texturing. Exact vine traversal links
remain committed room overlays; inventing a generic climb path from facade art would change gameplay
projection semantics rather than merely automate the visible contour.

At runtime, generated FFA supports deliberately emit no generic closure edges. Their
`room-facade` records consume the original room pixels once and map each direct south-facing wall
column at one source row per world-height cell. Committed fallback supports may still repeat a live
FFA cliff/vine metatile on an unowned edge; that conservative path is not used to fill missing
generated evidence.
