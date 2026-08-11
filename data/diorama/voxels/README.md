# Hand-woven voxel models

`model model=NAME` in `../shapes.txt` draws `NAME.vox` from this directory instead of the game's own
pixels. These are the objects whose shape a 16x16 tile seen from directly above simply does not
state — a stool's legs and a pot's belly are both in the vertical section the picture does not have.

**This is the exception, not the method.** `voxel`, which extrudes the game's own pixels, stays the
default for everything: it invents nothing and its silhouette is the object's real outline. A model
is a judgement about what an object looks like, made by hand, the same kind of authoring as
`shapes.txt` itself — and it is worth it only where the ROM genuinely cannot say.

## Weaving one

The `.vox` files are MagicaVoxel's format, so you can open, edit and save them in
[MagicaVoxel](https://ephtracy.github.io/) directly. They are also written from plain-text plans in
`src/`, which is how the ones here were made:

```sh
python3 tools/vox/weave.py data/diorama/voxels/src/stool.vxt   # -> ../stool.vox
```

A plan is layers from the ground up; the first row of a layer is the BACK of the object, so a layer
reads like the top-down view the game itself draws. See `src/stool.vxt` — it is commented.

Either way the game re-reads a `.vox` whenever its mtime moves, so saving in MagicaVoxel updates
the running window on the next frame.

## Rules

- **One model voxel is 1/16 of a cell**, the same size as one pixel of the game's artwork. A
  16x16x16 model exactly fills one cell and stands one cell tall. Nothing is scaled to fit — a
  model too big overhangs its cell visibly, because a model quietly stretched would make a
  mis-sized file look deliberate. `h=` scales the height on purpose; `lift=` raises it off the floor.
- **It is centred on its cell** in both horizontal axes and stands on the floor.
- **Use the room's own colours.** `./build/ffa --tune` prints each metatile's palette with the RGB
  each index resolves to; the models here are woven in map $03's four shades, which is why they sit
  in the room rather than on top of it.
- **A file with no palette is refused**, not given a default one. A model in colours nobody chose
  looks like a model drawn badly rather than like a file that lost its colours.
- **A name that does not resolve** is reported and the cell falls back to the game's own tile lying
  flat, so a typo cannot quietly blank an object.
