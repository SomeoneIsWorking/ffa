# Hand-woven voxel models

`model model=NAME` in an exact `../rooms/MM-XX-YY.scene` cell draws `NAME.vox` from this directory instead of the game's own
pixels. These are the objects whose shape a 16x16 tile seen from directly above simply does not
state — a stool's legs and a pot's belly are both in the vertical section the picture does not have.

This is the only path that creates volumetric geometry. A model is a judgement about what an
object looks like, made by hand, and every voxel shown in the game must exist in one of these files.
Tiles without a named model remain vanilla flat or upright artwork.

## Props in the LÖVE world

`../props/MM.props` places these models as landmarks of guest map `$MM`, one `prop NAME x y z` per
line (world units, centred base anchor, never scaled); `love/world/world_maps.lua` loads a map's file
when it exists, and `love/world/prop_collision.lua` makes its voxels block movement on that map only.
Map $00 has `00.props`; no other map has props yet. Trees and bushes are not props: they follow
their metatiles, so a cut bush loses its model.

A prop line may end with `paint=tile|game|own` (default `tile`). In LÖVE (love/render/prop_paint.lua)
`tile` colours each voxel with the game pixel above its column, `game` reads the voxel's palette
entries 1..4 as colour numbers 0..3, and `own` keeps the file's literal colours. Both game paints
resolve through the ramp of the metatile under the column and the frame's BG shade table, tops on
that table and sides one shade darker, the same rule the terrain uses. The scene-file `paint=front`
and `top=$NN` modes below belong to the C++ renderer; LÖVE does not read them.

Terrain is painted with the same colours, sides one shade darker; which picture each surface shows
is love/render/terrain_pictures.lua's rule over the kinds in `../metatiles/MM.metatiles`. A tree or
bush metatile stands its `model=` here on its cell (love/render/metatile_models.lua); a facade or
cliff picture shows once at the foot of its face, a vine hangs down its face, and the rest of a face
is its shelf's picture per unit. No picture is copied down a face. Where AoM's shape and FFA's art
disagree, the shape decides where a face is.

## The loop

```sh
# 1. author an explicit layered plan in src/; copy an existing plan only when its form matches
# 2. weave and place
uv run --frozen python tools/vox/weave.py data/diorama/voxels/src/stool.vxt
#    then in a room scene:    4,3 $1d model model=stool floor=$00
```

## Weaving one

The `.vox` files are MagicaVoxel's format, so you can open, edit and save them in
[MagicaVoxel](https://ephtracy.github.io/) directly. They are also written from plain-text plans in
`src/`, which is how the ones here were made:

```sh
uv run --frozen python tools/vox/weave.py data/diorama/voxels/src/stool.vxt   # -> ../stool.vox
# verify that every checked-in binary still comes from its reviewable plan
uv run --frozen python tools/vox/weave.py --check data/diorama/voxels/src/*.vxt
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
- **It is centred on its authored cell/group** in both horizontal axes and stands on the floor.
  `offset-x=`/`offset-z=` explicitly moves that placement when a model deliberately supports an
  adjacent object; the room file must state the offset rather than the renderer inferring it.
- **You weave the SHAPE. The game may supply the SURFACE.** `paint=tile`, the default, colours every
  authored voxel with the metatile pixel directly above it. This only paints an existing model; it
  never produces geometry. It follows the active palette (Game Boy shades or the colour mode).
- `paint=front` projects the grouped room artwork across model width and height when the source is
  a facade rather than a top view. `top=$NN` can independently name the upward-face artwork: the
  cliff room uses cliff pixels on its vertical fall and the room's grass tile on its shelf. These
  modes colour occupied voxels only; neither derives occupancy from a pixel.
- `paint=game` uses the .vox's palette entries 1..4 as the cell's colour indices 0..3 — for a shape
  whose shading has to be authored because it does not line up with the tile's pixels. `paint=own`
  uses the literal colours in the file, for something the game has no colour for.
- **A file with no palette is refused**, not given a default one. A model in colours nobody chose
  looks like a model drawn badly rather than like a file that lost its colours.
- **A name that does not resolve** is reported and the cell falls back to the game's own tile lying
  flat, so a typo cannot quietly blank an object.
