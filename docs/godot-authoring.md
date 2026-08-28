# Godot authoring

Godot is the editor and eventual shipping host for the native remake. Open the repository root as
a Godot project, then open `godot/main.tscn`. The `VoxelWorldPreview` node is a `@tool` scene: it
reads `data/diorama/terrain/*.terrain`, the map-wide contours in `00-map.terrain`, and the authored
spawn in `native-start.txt`; it builds the connected authored surfaces using one shared voxel size
of `1/16` world unit.

The **FFA voxel terrain** dock lists the hand-authored room files. Each room has a 10x8 elevation
grid; `-1` means void and positive values are world-unit elevations. Values can be entered in
sixteenth-unit increments and are written back to the same `.terrain` file with **Save terrain**.
Comments, facade lines, climb lines, and other authoring data remain in that source file.

The Godot editor scene previews topology without opening any ROM. The native game scene is
`godot/game.tscn`: during initialization it validates and decodes the player-supplied FFA ROM for
presentation/data assets, then advances ported and adapted native state over the authored voxel
floor query. It does not execute FFA ROM code, invoke the FFA emulator, or use the ROM as a gameplay
interpreter. This is an initialization/provisioning dependency, not a source of 3D topology. It
never opens an AoM ROM/cache or DX patch. The slice is not yet the default launcher: `./run.sh` remains
the verified C++/SDL product path until the Godot session owns the remaining game systems.

Run the native scene explicitly while testing it:

```sh
GODOT_FFA_ROM=path/to/ffa.gb godot --path . --scene res://godot/game.tscn
```

Launch the editor explicitly with:

```sh
godot --editor --path .
```
