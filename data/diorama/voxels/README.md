# Hand-woven voxel models

`model model=NAME` in `../shapes.txt` draws `NAME.vox` from this directory instead of the game's own
pixels. These are the objects whose shape a 16x16 tile seen from directly above simply does not
state — a stool's legs and a pot's belly are both in the vertical section the picture does not have.

**This is the exception, not the method.** `voxel`, which extrudes the game's own pixels, stays the
default for everything: it invents nothing and its silhouette is the object's real outline. A model
is a judgement about what an object looks like, made by hand, the same kind of authoring as
`shapes.txt` itself — and it is worth it only where the ROM genuinely cannot say.

## The loop

```sh
# 1. seed a plan from the pixels the game is drawing RIGHT NOW, in the room you are standing in
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --weave '$1a,9'

# 2. carve it. The plan holds the tile's own picture as a comment and one HEIGHT per pixel;
#    the height is the only thing a human has to supply, because the picture already exists.

# 3. weave and place
python3 tools/vox/weave.py data/diorama/voxels/src/map03-mt1a.vxt
#    then in ../shapes.txt:   03 $1a model model=map03-mt1a floor=$00
```

## Weaving one

The `.vox` files are MagicaVoxel's format, so you can open, edit and save them in
[MagicaVoxel](https://ephtracy.github.io/) directly. They are also written from plain-text plans in
`src/`, which is how the ones here were made:

```sh
python3 tools/vox/weave.py data/diorama/voxels/src/stool.vxt   # -> ../stool.vox
# verify that every checked-in binary still comes from its reviewable plan
python3 tools/vox/weave.py --check data/diorama/voxels/src/*.vxt
```

A plan is layers from the ground up; the first row of a layer is the BACK of the object, so a layer
reads like the top-down view the game itself draws. See `src/stool.vxt` — it is commented.

Either way the game re-reads a `.vox` whenever its mtime moves, so saving in MagicaVoxel updates
the running window on the next frame.

## Rules

- **One model voxel is 1/16 of a cell**, the same size as one pixel of the game's artwork. A
  16x16x16 model exactly fills one cell and stands one cell tall. Heights 0–15 use the compact
  one-character `heights` grid; taller columns use `heights decimal` with whitespace-separated
  decimal values, up to 256 voxels
  (the `.vox` coordinate limit). Nothing is scaled to fit — a
  model too big overhangs its cell visibly, because a model quietly stretched would make a
  mis-sized file look deliberate. `h=` scales the height on purpose; `lift=` raises it off the floor.
- **It is centred on its cell** in both horizontal axes and stands on the floor.
- **You weave the SHAPE. The game supplies the SURFACE.** `paint=tile`, the default, colours every
  voxel with the pixel of the game's own metatile standing directly above it — top and sides alike,
  exactly as an extruded voxel column is coloured. So a model is the game's object CONVERTED into
  voxels, not a separate drawing that happens to stand where the object was, and it is right on the
  base image, right on the coloured **DX** image, and it follows the scene's palette. This is the
  whole point; reach for the other two only when it fails.
- `paint=game` uses the .vox's palette entries 1..4 as the cell's colour indices 0..3 — for a shape
  whose shading has to be authored because it does not line up with the tile's pixels. `paint=own`
  uses the literal colours in the file, for something the game has no colour for.
- **A file with no palette is refused**, not given a default one. A model in colours nobody chose
  looks like a model drawn badly rather than like a file that lost its colours.
- **A name that does not resolve** is reported and the cell falls back to the game's own tile lying
  flat, so a typo cannot quietly blank an object.
