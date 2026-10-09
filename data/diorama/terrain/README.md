# Hand-authored map-$00 terrain

`00-XX-YY.terrain` (hex room coordinates) is one FFA room of 10x8 cells; `00-map.terrain` would
hold map-space `support` loops that cross rooms (map $00 has none, so the file is absent);
`00.plateau-heights` is the C++ oracle's calibrated plateau table. `love/world/terrain.lua` is the
shipping parser and the only walkability authority: `src/world/terrain_layout.cpp` reads the same
files for the C++ oracle and also validates them.

## What a room file says

- `level-row Z  L0 .. L9` — eight rows, ten levels each, in cell units on the 1/16 lattice (so
  `2.5` and `-0.5` are legal). `.` is no floor. A cell's FFA art is drawn on its top at that level,
  at the cell's own map position. `x` before a level (`x4.5`) marks a blocked cell: it keeps its
  floor for presentation but is not ground (`Terrain:ground_at` is nil), so no step lands on it.
- Walkable means AoM's walkable ground (G001: AoM owns the world layout, FFA the gameplay),
  classified per cell by `tools/aom_cell_classes.py`; every authored room is an AoM draft (issue
  0161). A blocked cell is still authored on a level none of its walkable neighbours share. The
  marker is needed because levels alone do not say which cells are walkable: 1024 AoM-blocked cells
  sit at whole levels like walkable ones (issue 0164). Every actor, spawn and attack object asks
  this ground through `love/world/walkability.lua`; FFA's tile collision is not consulted, and each
  draft reports where the two disagree.
- `climb gx0 gz0 gx1 gz1 wx0 wz0 wx1 wz1 bottom top half-width` — the guest path is the navigation
  corridor between exactly `bottom` and `top` (radius `half-width + 1/16` around the segment,
  including its ends); the world path places the C++ vine presentation. Keep each corridor off any
  other cell at `bottom` or `top`, or it connects that cell too.
- `facade`, `facade-support`, `support-closure` and `backdrop` are C++ oracle presentation only;
  the LÖVE parser ignores them and the C++ parser does not require them for a complete room, so a
  drafted room has none.
- `00-map.terrain` supports are hand-authored and override `floor_at` wherever they are higher,
  boundary included, so a support always overrides the edge of a lower neighbouring cell: a
  drafted room cannot keep a support over it. The room check reports every overridden cell. A map
  without supports has no map file; both parsers refuse a map file with no records. Support,
  facade and vine tests use the FFA-staged rooms in `tests/fixtures/terrain_long_cliff`.
  `data/generated/ffa-terrain/00-map.terrain` is a stale private output of a deleted generator
  that nothing reads.

## Drafting a room

`tools/room_draft.py` (maintainer tool; needs the private AoM cache and the FFA ROM) drafts a
complete room, checks it through the shipping parser and movement, and writes
`scratch/room-draft/00-XX-YY.{terrain,review.txt}`:

- `draft X,Y` drafts one room (a committed room is re-drafted as if absent, and the review shows the
  cell-by-cell difference); `batch ROOMS... [--rect X0,Y0:X1,Y1] [--app-gate]` drafts most-constrained
  first, each draft constraining the next, and writes `batch-summary.tsv` (at least one committed
  room must stay outside the batch: the shipping parser refuses a world with no cells); `check X,Y`
  checks a committed room; `promote X,Y` re-checks a reviewed draft with the App gate and copies it
  here; `mask 3,7 3,8 7,3` regenerates `love/app/authored_reach_pilot_walkable.lua`.
- Walkability, joins between cells and climbs come from AoM's collision only: ramps from sloped
  ground, ladders and vines from paired `$10` rails. A cell joins its neighbours only through its
  floor, the ground connected to its level, so a cliff foot inside a terrace cell is not a ramp.
  The solver rules are in `tools/room_draft_solver.py`; the checker (`tools/room_draft_check.py`)
  rejects entered blocked cells, joined cells left apart, separate regions joined, climb corridors
  touching another cell at their bottom or top level, support overrides, closed seam openings and
  an `x` marker that disagrees with AoM walkability.
- The review lists only what AoM leaves ambiguous (mixed cover, conflicting or stacked ground, narrow
  passages) and seam conflicts. Water is always blocked, a one-cell strip included: AoM's player
  never walks on water. `uv run --frozen python tools/room_draft.py --selftest` covers every rule
  without the cache.

## Authoring a room

For a room the draft cannot settle:

1. Look: `uv run --frozen python tools/aom_room_reference.py room X,Y` writes
   `scratch/aom-reference/00-XX-YY.{report.tsv,suggest.terrain,preview.png}`: FFA art with blocked
   cells tinted red, beside AoM's floor height in the source and world frames, and a draft
   `level-row` grid. It needs the private AoM cache (`data/generated/aom/M0000.aomworld`).
2. Author by hand from AoM's world-frame floors. Match the neighbouring rooms' levels along every
   seam AoM walks across.
3. Check: `uv run --frozen python tools/aom_room_reference.py compare X,Y` lists every cell more
   than 0.5 cell from the AoM median; keep only deliberate deviations and say why in the file's
   header. `luajit love/selftest.lua` must pass; `love/app/authored_reach_selftest.lua` walks the
   App from the spawn to story area (8,7), holds (3,8) and (7,3) in their own regions, which the
   spawn does not walk to (AoM reaches them through other maps or warps), and pins the walkable cells
   of (3,7) (3,8) (7,3) to the AoM masks in `love/app/authored_reach_pilot_walkable.lua`.
