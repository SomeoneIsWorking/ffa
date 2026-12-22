# Hand-authored terrain

`MM-XX-YY.terrain` (hex guest map and room coordinates) is one FFA room of 10x8 cells;
`MM-map.terrain` would hold that map's map-space `support` loops that cross rooms (no map has any, so
the files are absent); `00.plateau-heights` is the C++ oracle's calibrated map-$00 plateau table.
`love/world/terrain.lua` is the shipping parser and the only walkability authority, one `Terrain`
per guest map; `src/world/terrain_layout.cpp` reads the same files for the C++ oracle and also
validates them.

Rooms a hand-designed stage covers (`../stages/`, docs/plans/0188) are walked and drawn from the stage in LÖVE;
their files here remain for the C++ oracle.

A map is authored when it has a room file here; `love/world/world_maps.lua` discovers it, and its
art, collision and room scripts are decoded from the player's ROM per map, so adding a map is data
only. Authored today: map $00 (the overworld); map $0E's Topple (0,0) (1,0) (0,1) (1,1), Wendel
(0..2,6..7), Jadd (0,4) (0,5) (1,5) and (6,2); Topple's interiors 02(0,0) 02(0,1) 03(0,0) 03(0,1) 04(0,1);
the Mattock cave 0D(0,5) 0D(0,6) 0D(0,7); and map $01's (4,0) (7,0) (3,1) (4,1) (7,1) (3,3) and the
Kraken arena (0,7) (1,7). A script load to any other location is offstage (issue 0156). `data/diorama/props/MM.props` holds a
map's voxel props; `data/diorama/native-start.txt` the New Game spawn, on map $00.

## What a room file says

- `level-row Z  L0 .. L9` — eight rows, ten levels each, in cell units on the 1/16 lattice (so
  `2.5` and `-0.5` are legal). `.` is no floor. A cell's FFA art is drawn on its top at that level,
  at the cell's own map position. `x` before a level (`x4.5`) marks a blocked cell: it keeps its
  floor for presentation but is not ground (`Terrain:ground_at` is nil), so no step lands on it.
- A position is an actor's feet, in AoM's frame. Feet inside a cell stand on it; feet on a row edge
  stand on both rows of their room, preferring ground at the actor's own level, and a step lands only
  on ground that is, or shares an edge with, ground it leaves (`Terrain:standing_cell`). So feet reach
  the line of a wall north or south of their cell, where FFA's door touches fire and its landings
  stand. Columns stay half-open, and a room seam belongs to the room below. FFA's own probe tests the
  object's lower 8px row, half a cell north of its feet; at every 8px-aligned position that row is
  one of the feet's cells (issue 0184).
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
- `top-row Z`, `face-row Z`, `seen-row Z` — ten AoM surface classes each (`.` for none): the class of
  the cell's top (a standing house or fixture mesh, or a placed tree, bush, boulder or fixture from
  the room's `.odt`, wins), of the faces it owns, and of what AoM shows where FFA draws the cell's
  picture under its camera (`-face` when upright). They are presentation only, written by
  `tools/room_draft.py surfaces` from AoM's room models and object placements (tools/aom_surfaces.py;
  the tables in `../aom-surfaces/` name each texture and each placed kind `object_NN`, judged from the
  FFA picture under it); a room has all eight rows of a record or none, and the C++ parser skips them.
- `corner-row Z` — ten tokens (`nw`, `ne`, `sw`, `se` or `.`): the corner whose triangle AoM's
  ground stands higher in when it cuts the cell along a diagonal; the LÖVE view draws such a cell as a
  voxel staircase (love/render/terrain_shape.lua). Presentation only; written with the surface rows.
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

## AoM registration per map

Drafting reads AoM's collision for the FFA map through a registration in `tools/aom_world_cache.py`
(`REGISTRATIONS`): for each FFA room, a `RoomSource` naming the AoM map, the AoM room and the
room-local AoM cell that FFA cell (0,0) lies on. One AoM room may feed several FFA rooms, and one FFA
map may mix AoM maps. The window is cut from the AoM room and clipped to the FFA room's 10x8 cells.

AoM rooms are not a uniform grid. The engine places room (x, y) of type t at [x*W_t, (x+1)*W_t) by
[y*H_t, (y+1)*H_t) AoM units (30 per cell) from its `roomInfo_NN` table (`tools/aom_engine_rooms.py`
documents the format and the engine functions): most rooms are 300x240 (10x8 cells), dungeon rooms
such as M0011's are 330x270 (11x9), and M0023 (5,0), the Kraken arena, is 600x240 (20x8). Event
boxes and `mapjump` landings are room-local. `tools/aom_world_import.py` clips each room's collision
to that extent and stores it in its own frame; an engine room with no `.scol` (M0001 (0,5..8),
M0013 (6,4), M0016 (1,2), M0027 (9,1) (5,3) (3,5)) or with collision outside its extent (M0027 (5,4)
(3,6)) is listed and has no collision.

Which AoM window models which FFA room is decided by `tools/aom_correspondence.py` and recorded in
[docs/aom-correspondence.md](../../../docs/aom-correspondence.md): door boxes against FFA's `$F3`/`$F4` loads, round trips, touch triggers
and room-shape agreement, each window proven, likely or without evidence. A registration names only
proven windows; `aom_correspondence.py check` fails if one is not.

| FFA map | Registered windows |
|---|---|
| `$00` overworld | M0000 (0..15, 0..15) identity; AoM's appended y=16 row has no FFA room |
| `$01` | (4,0) M0017 (1,6); (7,0) M0024 (5,4) +(0,-2); (3,1) M0024 (6,8) +(0,-2); (4,1) M0024 (7,8) +(0,-2); (7,1) M0024 (5,2) +(0,-3); (3,3) M0022 (10,6) +(0,-1); the Kraken arena M0023 (5,0): (0,7) +(0,4), (1,7) +(10,2) |
| `$02` shops | (0,0) M0002 (6,0), (0,1) M0002 (7,0) |
| `$03` houses | (0,0) M0002 (5,0), (0,1) M0002 (3,0) |
| `$04` inn | (0,1) M0002 (4,0) |
| `$0D` Mattock cave | (0,5..7) M0011 (0,0..2) |
| `$0E` | Topple M0002 (0..1,0..1) identity; Jadd M0006 (0..1,3..5); Menos M0005 (5..6,3); Wendel M0003 (0..2,6..7); (1,2) M0024 (6,0); (6,2) M0016 (4,1) +(0,1); (4,4) (5,4) M0022 (5..6,4) +(0,2); (3,5) M0025 (0,1) +(0,4); (4,5) M0022 (7,12) +(1,-1); (5,5) M0022 (8,12) +(-1,-1); (7,7) M0026 (2,0) |

The Mattock cave's rooms are drafted from M0011's real placement and join at their seams (0175).
AoM's rocks are ground; FFA's attack-class gates close them in play (`love/game/room_tile_mutation.lua`).

In Topple, script_0291 at 0E(0,1) cell (7,7) is `out_1`. AoM's `mapjump(2,0,1,225,200)` from M0000
(8,7) lands at cell (7.5, 6.7) of room (0,1); FFA's `$F4` from 00(8,7) lands at (7.5, 7.0).

FFA's generic interior maps $02/$03/$04 are shared by several locations; a room follows FFA's room
identity and is drafted from the AoM room of the location the story reaches first (Topple for all
five). The other locations that load these rooms have no AoM comparison yet. AoM's houses are six
cells wide (columns 2..7) against FFA's eight, so 8 to 16 cells per interior are open in FFA and
blocked in the authored world; the review lists them.

The cache for each AoM map is built from the player's own Android APK by `tools/aom_world_import.py
--archive PATH --aom-map N` (collision only; a bare `sk1.mpk` needs `--engine` with the APK's
libmcfandroid.so). It also writes `M####.aomlinks.json`, the room's event boxes and their jumps,
which the census reads. An existing cache is kept when the rebuild is bit-identical and refused
otherwise unless `--replace`; M0000 and M0002 rebuild bit for bit.

## Drafting a room

`tools/room_draft.py [--map MM]` (maintainer tool; needs the map's private AoM cache and the FFA
ROM; `--map` defaults to 00) drafts a complete room, checks it through the shipping parser and
movement, and writes `scratch/room-draft/MM-XX-YY.{terrain,review.txt}`:

- `draft X,Y` drafts one room (a committed room is re-drafted as if absent, and the review shows the
  cell-by-cell difference); `batch ROOMS... [--rect X0,Y0:X1,Y1] [--app-gate]` drafts most-constrained
  first, each draft constraining the next, and writes `batch-summary.tsv` (a map's first
  rooms draft against an empty world); `check X,Y`
  checks a committed room; `promote X,Y` re-checks a reviewed draft with the App gate and copies it
  here; `mask 3,7 3,8 7,3` regenerates map $00's `love/app/authored_reach_pilot_walkable.lua`.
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

1. Look: `uv run --frozen python tools/aom_room_reference.py [--map MM] room X,Y` writes
   `scratch/aom-reference/MM-XX-YY.{report.tsv,suggest.terrain,preview.png}`: FFA art with blocked
   cells tinted red, beside AoM's floor height in the source and world frames, and a draft
   `level-row` grid. It needs the map's private AoM cache (`data/generated/aom/M####.aomworld`).
2. Author by hand from AoM's world-frame floors. Match the neighbouring rooms' levels along every
   seam AoM walks across.
3. Check: `uv run --frozen python tools/aom_room_reference.py [--map MM] compare X,Y` lists every cell more
   than 0.5 cell from the AoM median; keep only deliberate deviations and say why in the file's
   header. `luajit love/selftest.lua` must pass; `love/app/authored_reach_selftest.lua` walks the
   App from the spawn to story area (8,7), holds (3,8) and (7,3) in their own regions, which the
   spawn does not walk to (AoM reaches them through other maps or warps), and pins the walkable cells
   of (3,7) (3,8) (7,3) to the AoM masks in `love/app/authored_reach_pilot_walkable.lua`.
