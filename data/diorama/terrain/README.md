# Hand-authored map-$00 terrain

`00-XX-YY.terrain` (hex room coordinates) is one FFA room of 10x8 cells; `00-map.terrain` holds the
map-space `support` loops that cross rooms; `00.plateau-heights` is the C++ oracle's calibrated
plateau table. `love/world/terrain.lua` is the shipping parser and the only walkability authority:
`src/world/terrain_layout.cpp` reads the same files for the C++ oracle and also validates them.

## What a room file says

- `level-row Z  L0 .. L9` — eight rows, ten levels each, in cell units on the 1/16 lattice (so
  `2.5` and `-0.5` are legal). `.` is no floor. A cell's FFA art is drawn on its top at that level,
  at the cell's own map position.
- Movement only steps between equal levels, so a blocked FFA cell is authored on a level none of its
  walkable neighbours share. Walkable means FFA open land (`$30` in the metatile's land bits); half
  tiles are blocked at cell granularity.
- `climb gx0 gz0 gx1 gz1 wx0 wz0 wx1 wz1 bottom top half-width` — the guest path is the navigation
  corridor between exactly `bottom` and `top` (radius `half-width + 1/16` around the segment,
  including its ends); the world path places the C++ vine presentation. Keep each corridor off any
  other cell at `bottom` or `top`, or it connects that cell too.
- `facade`, `facade-support`, `support-closure` and `backdrop` are C++ oracle presentation only;
  the LÖVE parser ignores them.

## Authoring a room

1. Look: `uv run --frozen python tools/aom_room_reference.py room X,Y` writes
   `scratch/aom-reference/00-XX-YY.{report.tsv,suggest.terrain,preview.png}`: FFA art with blocked
   cells tinted red, beside AoM's floor height in the source and world frames, and a draft
   `level-row` grid. It needs the private AoM cache (`data/generated/aom/M0000.aomworld`).
2. Author by hand. FFA decides walkable/blocked; AoM's world-frame medians suggest heights and
   staging. The draft is never copied wholesale: it leaves walls as `.` and knows nothing of FFA's
   blocking. Match the neighbouring rooms' levels along every seam the FFA art crosses.
3. Check: `uv run --frozen python tools/aom_room_reference.py compare X,Y` lists every cell more
   than 0.5 cell from the AoM median; keep only deliberate deviations and say why in the file's
   header. `luajit love/selftest.lua` must pass; `love/app/authored_reach_selftest.lua` walks the
   App from the spawn and pins its pilot rooms' walkable cells to FFA open land.
