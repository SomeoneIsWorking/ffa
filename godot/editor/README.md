# Terrain inspection overlay

`terrain_inspection_overlay.gd` is a transient `@tool` `Node3D` for inspecting one
hand-authored room in the Godot 3D editor. It renders the room's 10x8 cell layout, a
1/16 subdivision lattice on each authored cell, a room boundary, and billboarded labels
containing local cell coordinates, source level, and quantized voxel count.

The overlay does not parse terrain text itself. It preloads
`res://godot/world/terrain_document.gd` and consumes its `load_from_file()` and `level_at()`
API. It has no AoM, DX, or ROM runtime input.

## Open the ready-made inspection scene

From the repository root:

```sh
Godot_v4.6.2-stable_mono_linux_x86_64/Godot_v4.6.2-stable_mono_linux.x86_64 \
  --editor --path . godot/editor/terrain_inspection_overlay.tscn
```

In the 3D viewport, select the `TerrainInspectionOverlay` node and use the Inspector to
change `terrain_path`, `room_coordinate`, or the visibility toggles. Increment `rebuild_token`
to force a fresh source read after an external edit. The scene is a convenient authoring
fixture; its generated mesh and labels are intentionally not saved into the scene.

## Compose it later

The narrow API is:

```gdscript
var overlay = preload("res://godot/editor/terrain_inspection_overlay.gd").new()
add_child(overlay)
overlay.inspect_path(path, Vector3i(map_id, room_x, room_y), "optional label")
# or bind a document already loaded by the owning dock:
overlay.inspect_document(document, Vector3i(map_id, room_x, room_y))
var facts: Dictionary = overlay.get_inspection_summary()
```

Call `reload()` after the owning editor saves the source, and `clear()` when the selected
room is removed. The overlay's `VOXEL_SIZE` is intentionally fixed at `1.0 / 16.0`; there
is no per-node scale override that could introduce a second lattice.

## Headless contract test

```sh
Godot_v4.6.2-stable_mono_linux_x86_64/Godot_v4.6.2-stable_mono_linux.x86_64 \
  --headless --path . \
  --script res://godot/editor/terrain_inspection_overlay_self_test.gd
```

The test checks the production overlay against a real terrain document, including room
dimensions, coordinates, authored/void counts, and the 1/16 lattice invariant. It does not
render or write game data.
