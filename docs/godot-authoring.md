# Godot authoring

Godot is the editor and eventual shipping host for the native remake. Open the repository root as
a Godot project, then open `godot/main.tscn`. The `VoxelWorldPreview` node is a `@tool` scene: it
reads `data/diorama/terrain/*.terrain` and builds the connected authored surfaces using one shared
voxel size of `1/16` world unit.

The **FFA voxel terrain** dock lists the hand-authored room files. Each room has a 10x8 elevation
grid; `-1` means void and positive values are world-unit elevations. Values can be entered in
sixteenth-unit increments and are written back to the same `.terrain` file with **Save terrain**.
Comments, facade lines, climb lines, and other authoring data remain in that source file.

The Godot scene currently previews topology only. It deliberately does not read an AoM ROM, an AoM
cache, a DX patch, or a generated source-runtime asset. The eventual game will read only the
player-supplied FFA ROM for presentation assets. Until the FFA asset loader and native simulation
are ported, `./run.sh` remains the verified C++/SDL product path; launch the editor explicitly with:

```sh
Godot_v4.6.2-stable_mono_linux_x86_64/Godot_v4.6.2-stable_mono_linux.x86_64 --editor --path .
```
