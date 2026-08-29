# Godot authoring

Godot is the editor and shipping host for the native remake. Open the repository root as
a Godot project, then open `godot/main.tscn`. The `VoxelWorldPreview` node is a `@tool` scene: it
reads `data/diorama/terrain/*.terrain`, the map-wide contours in `00-map.terrain`, and the authored
spawn in `native-start.txt`; it builds the connected authored surfaces using one shared voxel size
of `1/16` world unit. The checked-in map currently contains a forty-eight-room authored region
around map-$00's original twelve-room core; the room sources remain ordinary editable inputs, not
generated terrain.

The **FFA voxel terrain** dock lists the hand-authored room files. Each room has a 10x8 elevation
grid; `-1` means void and positive values are world-unit elevations. Values can be entered in
sixteenth-unit increments and are written back to the same `.terrain` file with **Save terrain**.
Comments, facade lines, climb lines, and other authoring data remain in that source file.

The native scene and editor preview also read `data/diorama/native-props.txt`. Each `prop` record
places a checked-in MagicaVoxel model from `data/diorama/voxels/` at a centered, 1/16-aligned base
anchor. The model's occupancy and palette are authored in the `.vox` file; the Godot owner emits
only exposed voxel faces and does not create collision or infer shape from ROM art.

The topology self-test checks room-key coverage, room-floor count, support seams, parsed climb
records, elevation-aware movement, and a connected
component census. The current extension is deliberately authored across the west, north, east, and
south edges of the original region, so movement can leave the initial 4x3 cluster without a
generated fallback or an AoM runtime dependency.

The Godot editor scene previews topology without opening any ROM. The native game scene is
`godot/game.tscn`: during initialization it validates and decodes the player-supplied FFA ROM for
presentation/data assets, then advances ported and adapted native state over the authored voxel
floor query. It does not execute FFA ROM code, invoke the FFA emulator, or use the ROM as a gameplay
interpreter. This is an initialization/provisioning dependency, not a source of 3D topology. It
never opens an AoM ROM/cache or DX patch. `./run.sh` launches this native scene by default; the
legacy C++/SDL oracle remains available directly from its built executable for development checks.

Run the native scene explicitly while testing it:

```sh
GODOT_FFA_ROM=path/to/ffa.gb ./run.sh
```

Launch the editor explicitly with:

```sh
./run.sh --editor
```
