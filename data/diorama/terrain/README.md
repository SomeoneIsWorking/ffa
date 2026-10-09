# Hand-authored terrain

`MM-XX-YY.terrain` (hex guest map and room coordinates) is one FFA room of 10x8 cells;
`MM-map.terrain` would hold that map's map-space `support` loops that cross rooms (no map has any, so
the files are absent); `00.plateau-heights` is the C++ oracle's calibrated map-$00 plateau table.
`love/world/terrain.lua` is the shipping parser and the only walkability authority, one `Terrain`
per guest map; `src/world/terrain_layout.cpp` reads the same files for the C++ oracle and also
validates them.

A map is authored when it has a room file here; `love/world/world_maps.lua` discovers it, and its
art, collision and room scripts are decoded from the player's ROM per map, so adding a map is data
only. Authored today: map $00 (the overworld), map $0E rooms (0,0) (1,0) (0,1) (1,1) (Topple), and
Topple's interiors 02(0,0) 02(0,1) 03(0,0) 03(0,1) 04(0,1), and the Mattock cave 0D(0,5) 0D(0,6)
0D(0,7). A script load to any other location is offstage (issue 0156). `data/diorama/props/MM.props` holds a
map's voxel props; `data/diorama/native-start.txt` the New Game spawn, on map $00.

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

## AoM registration per map

Drafting reads AoM's collision for the FFA map through a registration in `tools/aom_world_cache.py`
(`REGISTRATIONS`): the AoM map and, for each FFA room it models, the AoM room. AoM's collision is
map-absolute (AoM room (x, y) spans cells x*10..x*10+10 and y*8..y*8+8, 30 AoM units per cell); a
registered AoM room's triangles are moved by whole rooms onto its FFA room, and one AoM room models
at most one FFA room.

| FFA map | AoM map | FFA room -> AoM room | Evidence |
|---|---|---|---|
| `$00` overworld | `M0000` | (0..15, 0..15) identity | AoM's appended y=16 row has no FFA room |
| `$0E` Topple | `M0002` | (0,0) (1,0) (0,1) (1,1) identity | every FFA touch trigger sits on an AoM `EvBoxOne` door cell of the same room |
| `$02` shops | `M0002` | (0,0) -> (6,0), (0,1) -> (7,0) | script_02a6 at 0E(1,0) (3,3) and `in_1` (both shops sell the Key and Mattock); script_02a7 at 0E(1,0) (6,4) and `in_2` |
| `$03` houses | `M0002` | (0,0) -> (5,0), (0,1) -> (3,0) | script_02a9 at 0E(0,1) (3,4) and `in_1`; script_02aa at 0E(0,0) (2,3) and `in_1` |
| `$04` inn | `M0002` | (0,1) -> (4,0) | script_02a8 at 0E(0,1) (7,2) and `in_2` |
| `$0D` Mattock cave | `M0011` | (0,5) -> (0,0), (0,6) -> (0,1), (0,7) -> (0,2) | 0D(0,5) touch (8,1) script_039d and 0D(0,7) touch (8,6) script_039e are M0011 (0,0) and (0,2) `in_1`; M0000_09_06 `in_2` (6,1.4) enters M0011 (0,2) where script_039c (00(9,6) (6,1)) enters 0D(0,7) |

The cave's AoM rooms have no floor across their seams, and AoM's box over 00(9,5)'s mouth is
commented out, so 0D(0,6) and 0D(0,5) are not reached on foot (issue 0175). AoM's rocks are
ground; FFA's attack-class gates close them in play (`love/game/room_tile_mutation.lua`).

Map `$01` has no registration (issue 0179). Its only proven rooms, 01(0,7) and 01(1,7) (the Kraken
arena: 00(0,14) `in_01` and 0B(3,2) `down_1`), are both modelled by M0023 (5,0), whose collision lies
off its own room cell, so `aom_world_import.py --aom-map 23` refuses the map and no whole-room move
aligns both FFA rooms. The forest after the Battle Axe is a different map-$01 component with no AoM
evidence yet.

In Topple, script_0291 at 0E(0,1) cell (7,7) is `out_1`. AoM's `mapjump(2,0,1,225,200)` from M0000
(8,7) lands at cell (7.5, 6.7) of room (0,1); FFA's `$F4` from 00(8,7) lands at (7.5, 7.0).

FFA's generic interior maps $02/$03/$04 are shared by several locations; a room follows FFA's room
identity and is drafted from the AoM room of the location the story reaches first (Topple for all
five). The other locations that load these rooms have no AoM comparison yet. AoM's houses are six
cells wide (columns 2..7) against FFA's eight, so 8 to 16 cells per interior are open in FFA and
blocked in the authored world; the review lists them.

The cache for each AoM map is built from the player's own archive by `tools/aom_world_import.py
--archive PATH --aom-map N` (collision only; `sk1.mpk` or the Android APK holding it). Rebuilding
M0000's collision reproduces the existing cache's 75143 triangles bit for bit.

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
