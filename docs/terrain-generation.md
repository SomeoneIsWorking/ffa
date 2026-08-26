# Whole-map terrain generation

Map `$00` has a proven AoM registration and an optional private SMDL runtime path. The former
sampled-floor cache remains disabled: closing floor triangles into support boxes invented giant
columns and pits. The replacement preserves each active room's actual SMDL triangles:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
python3 tools/generate_aom_world_mesh.py
```

It decodes 272/272 M0000 meshes and writes 256/256 versioned, room-owned streams under the
gitignored `data/generated/aom_mesh/`. Runtime needs neither the archive nor the AoM parser. The C++
loader rejects wrong map/room identity, non-triangle counts, exact-size mismatches, oversized
streams, and non-finite fields. `app/live_scene` selects the active room and samples its surface for
the camera height. Topology is preserved; SMDL materials/UVs/textures are not yet carried, so the
runtime uses neutral vertex colours.

The floor/support generator writes diagnostic comparison data under `scratch/` only:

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
generated support text is committed. It refuses `data/generated/terrain/00-map.terrain`: neither
collision floors nor collision-gated visual floors preserve the SMDL wall mesh, and treating either
as a runtime surface repeats the falsified box-closure mechanism. A normal launch uses the eight
committed supports and never opens an AoM archive or parser.

The FFA-only contour pass remains a useful independent instrument and no-AoM fallback:

```sh
FFA_ROM=/path/to/base-ffa.gb python3 tools/generate_ffa_world_terrain.py
```

It decodes all 256 connected FFA rooms, treats cliff/vine cells as projected vertical facades, and
measures 15 horizontal components, 22 directed descent candidates, and 15/15 paths to the base. The
three closed islands in room `(7,4)` independently resolve to areas/levels 10/6, 6/4, and 4/5. This
does **not** recover the complete world height field: ramps, gates, and passages reconnect most
terraces to the 14,967-cell base component, leaving only 155 elevated cap cells around 5,358 facade
cells. Its sparse full-world render falsified its former use as the primary terrain generator.

## Authority and filtering

FFA supplies a source-picture projection and exact local traversal art. Vita collision supplies
traversal floors, while Vita SMDL supplies visible walls; neither can replace the other. `--scope
full` and `--scope evidenced` are diagnostic selections only. The runtime format carries the private
SMDL triangles themselves rather than synthesizing walls around floor samples.

FFA's own cap projection is still measurable: a horizontal cap painted at source row `z` and
relative height `h` belongs at `world_z = z + h`. In room `(7,4)`, leaving z unchanged matched 0/20
cap cells within one AoM height unit; unprojecting by `+h` matched 12/20. The empirical remake fit is
slightly deformed, but no AoM-fitted coefficient is baked into the FFA rule.

A room file with all eight `level-row` records is the runtime's complete FFA-authored topology
authority. Diagnostic support files retain the named committed supports so facade/climb references
remain parseable, but are not loaded by the product. The contour solver remains the independent
regression: room `(7,4)` derives the same three areas and levels.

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
- The C++ loader clips every map-space support, validates reversed equal seam edges, and rejects the
  complete generated topology on any mismatch.

The generators print denominators for decoded rooms/cells, collision/facade triangles, quantization,
authored-room replacements, occupied voxels, levels, and emitted supports. Their selftests exercise
the collision raster, contour graph, registration-independent packing, and climb refusal without
requiring either game.

The generators automate static terrain geometry and closure texturing. Exact vine traversal links
remain committed room overlays; inventing a generic climb path from facade art would change gameplay
projection semantics rather than merely automate the visible contour.

At runtime, generated closure edges use the nearest eligible live FFA cliff/vine metatile when their
named wall tile is absent. `terrain_wall_geometry` repeats that 16-pixel picture at a fixed one-cell
scale in X/Z and Y and clips fractional tails. The generated support's edge length therefore changes
the number of repeats, not the size of the artwork or the authored contour. Authored facade strips
remain a separate fitted-art path because their source column count is part of the room overlay.
