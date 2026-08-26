# Whole-map terrain generation

Map `$00` has two offline terrain sources. The current full-world match reads the user's Vita
collision archive, registers the complete AoM overworld to FFA map space, and writes only a private
runtime cache:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_world_terrain.py --archive "$AOM_VITA_ARCHIVE" --scope full
```

The Vita archive contains 272/272 M0000 collision cells in a complete 16×17 rectangle. The measured
registration is 30 AoM units per FFA metatile, with identical X/Z origin and orientation. AoM's
17th row is appended south; the rasterizer clips it to FFA's canonical 160×128-cell footprint. It
does not apply the tempting one-room Z offset: a 20,480-cell facade comparison scores identity at
0.740 balanced accuracy versus 0.593 for `Z+8`, and every FFA room row chooses the same-numbered AoM
row. The generator rasterizes 18,408 floor/ramp triangles to 144,298 occupied quarter-cell voxels,
preserves three exact FFA-authored room topologies, and packs the remainder into private supports.

The generator writes `data/generated/terrain/00-map.terrain`. `data/generated/` is gitignored. No
game content or generated support text is committed. A normal launch never opens an AoM archive or
parser: `SceneAssets` reads the generated terrain text and overlays the committed
`data/diorama/terrain/MM-XX-YY.terrain` FFA art/climb files. Without the private cache, the runtime
falls back to the eight committed supports.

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

FFA supplies a source-picture projection and exact local traversal art; Vita collision supplies the
complete remake height field selected by `--scope full`. `--scope evidenced` preserves the older,
more conservative importer that removes collision components outside rooms with FFA cliff/vine art.
It remains available for differential work, but it is not the full-world matching mode.

FFA's own cap projection is still measurable: a horizontal cap painted at source row `z` and
relative height `h` belongs at `world_z = z + h`. In room `(7,4)`, leaving z unchanged matched 0/20
cap cells within one AoM height unit; unprojecting by `+h` matched 12/20. The empirical remake fit is
slightly deformed, but no AoM-fitted coefficient is baked into the FFA rule.

A room file with all eight `level-row` records is a complete FFA-authored topology override, not a
hint to blend with an inferred map component. The generator removes derived voxels in those rooms
before packing, then seeds the named committed supports. This preserves the stable names used by
their facade and climb overlays while the contour solver acts as an independent regression: room
`(7,4)` derives the same three areas and levels.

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
  --ffa-terrain data/generated/terrain/00-map.terrain
```

The tool writes private comparison/residual PNGs under `scratch/`, reports all room/mesh/triangle
denominators, and renders both sources through the exact same `View`. The validated run repacked
145,224 occupied private-cache voxels into 16,995 preview rectangles and compared them with 72,096
clipped AoM collision triangles. The large-scale massifs align; remaining residuals include the
quarter-cell staircase representation and the three deliberately preserved exact FFA rooms.

`render_aom_connected_map.py` remains the local untextured SMDL viewer. It now decodes all 272 visual
meshes before clipping because AoM filenames are storage ownership, not spatial ownership:
`M0000_07_03.smdl`, for example, spans several columns and rows. Selecting only the nine filenames
around a 3×3 crop silently omitted intersecting geometry. Static SMDL vertices already contain their
world position, so adding `(room_x*300, room_y*240)` would double-translate them.

## Voxel conversion and invariants

- Vita floor samples and FFA-only elevated metatiles share the renderer's four-voxels-per-cell grid.
  Vita slopes may occupy quarter levels; FFA contour levels are integral.
- The eight exact committed supports seed the output and retain their stable names for existing
  facade/climb overlays. Derived contours do not replace those records.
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
