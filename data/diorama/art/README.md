# Hand-designed art for the diorama

`art=NAME` / `ground=NAME` in `../shapes.txt` resolves to `NAME.png` in this directory. The file is
read by the project's own PNG reader (`src/core/png.cpp`) into an RGBA atlas and drawn by its own
alpha-tested pass (`src/world/art_assets.cpp`). An asset's PIXEL SIZE states its footprint: 64 px
per cell, and an asset shorter than the run it covers tiles along it. A name that does not resolve
is reported and the object falls back to the game's own tiles.

**Nothing lives here today, and that is a result, not an omission.** A full hand-drawn set was made
for the house interior in the DMG's four shades and then deleted: voxels of the game's own pixels
beat it everywhere the two were compared. The seam is kept because it works and because a future
object may genuinely need artwork the ROM does not contain — but the default for anything solid is
`voxel`, not a drawing.
