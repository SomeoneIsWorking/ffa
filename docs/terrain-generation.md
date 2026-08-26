# Whole-map terrain generation

Map `$00` terrain is derived from the FFA ROM in one offline pass:

```sh
FFA_ROM=/path/to/base-ffa.gb \
python3 tools/generate_ffa_world_terrain.py
```

The tool decodes all 256 connected FFA rooms, treats cliff/vine cells as projected vertical
facades, labels the remaining horizontal components, and scans each facade south to the next
component. The number of contiguous facade rows is the directed relative-height constraint. A
shortest descending path to the largest boundary-connected component produces one terrain level per
terrace. The measured map has 5,358 facade cells, 15 horizontal components, 22 directed descent
candidates (15 selected shortest-path edges), and all 15 components reach the base. The three islands in room `(7,4)` independently resolve to
areas/levels 10/6, 6/4, and 4/5—the existing exact topology.

The generator writes `data/generated/terrain/00-map.terrain`. `data/generated/` is gitignored. No
AoM mesh, archive, texture, parser, or path is required. When the generated map file exists,
`SceneAssets` loads its map-space supports and overlays the committed
`data/diorama/terrain/MM-XX-YY.terrain` FFA art/climb files. Without the cache, the runtime falls
back to the eight committed supports.

## Authority and filtering

FFA supplies both the connected cap plan and relative elevation. A horizontal component does not
receive height merely because it is disconnected after removing walls: only a directed chain of
contiguous south-facing facade rows can raise it. This distinction is the root cause of the earlier
false negative in claim C090, which flood-filled all non-cliff cells and discarded the facade depth
before asking whether it encoded a contour.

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

## AoM/Vita comparison

AoM remains an independent visual comparison, not the terrain source. The installed Vita archive can
be rendered as a connected 3×3 visual mesh, with static `.smdl` vertices kept in their already-authored
world coordinates:

```sh
AOM_REPO=/path/to/adventuresofmana \
AOM_VITA_ARCHIVE=/path/to/Vita/assets_psvita/sk1/sk1.mpk \
python3 tools/render_aom_connected_map.py --center 7,5 --radius 1
```

The tool writes a private PNG and connected OBJ under `scratch/`, reports archive/mesh/triangle
denominators, and clips multi-cell room meshes to the requested map window. Adding `(room_x*300,
room_y*240)` would double-translate the meshes and is explicitly forbidden.

The older `tools/generate_world_terrain.py` collision importer is retained as a differential source.
It can still decode all 256 M0000 `.scol` rooms from a user-supplied Android or Vita archive, but its
output is not the default FFA topology.

## Voxel conversion and invariants

- Each elevated FFA metatile becomes an exact 4×4 block on the renderer's quarter-cell grid; its
  contour level becomes the support's integer Y level.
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

The generator prints denominators for decoded rooms/cells, facade cells, horizontal components,
descent candidates, selected shortest-path edges, reached components, authored-room replacements, occupied voxels, levels, and
emitted supports. `--selftest` exercises the contour graph and exact component-to-quarter-cell
conversion without requiring either game.

The current generator automates contour geometry and closure texturing. Exact vine traversal links
remain committed room overlays; inventing a generic climb path from facade art would change gameplay
projection semantics rather than merely automate the visible contour.

At runtime, generated closure edges use the nearest eligible live FFA cliff/vine metatile when their
named wall tile is absent. `terrain_wall_geometry` repeats that 16-pixel picture at a fixed one-cell
scale in X/Z and Y and clips fractional tails. The generated support's edge length therefore changes
the number of repeats, not the size of the artwork or the authored contour. Authored facade strips
remain a separate fitted-art path because their source column count is part of the room overlay.
