# Terrain files

The game's world is in `../stages/` and `../dungeons/`, designed by hand (docs/plans/0188, 0192). No room of it is in this
format any more. The format stays because the tests describe their small rooms in it (`tests/fixtures/terrain_*`) and the C++
comparison program reads it; `love/world/terrain.lua` and `src/world/terrain_layout.cpp` are its two readers.

`00.plateau-heights` gives the C++ program one height for each plateau of map $00's picture.

`MM-XX-YY.terrain` (hex map and room) is one room of 10x8 cells; `MM-map.terrain` holds a map's loops that cross rooms and may be absent.

- `level-row Z  L0 .. L9`: eight rows of ten levels, in cells on a 1/16 lattice. `.` is no floor; `x` before a level is a cell with
  a floor nobody can walk on.
- A position is an actor's feet. Feet inside a cell stand on it; feet on a row edge stand on both rows of their room, preferring
  ground at the actor's level, and a step lands only on ground that is, or shares an edge with, ground it leaves
  (`Terrain:standing_cell`, issue 0184). Columns are half-open, and a room seam belongs to the room below.
- `climb gx0 gz0 gx1 gz1 wx0 wz0 wx1 wz1 bottom top half-width`: the first path is the corridor between exactly `bottom` and `top`;
  the second places the C++ program's vine. Keep it off any other cell at `bottom` or `top`.
- `top-row`, `face-row`, `seen-row`, `corner-row`: what kind of surface each cell shows; presentation only.
- `support`: a closed loop of raised ground that overrides lower cells under it, its edge included.
- `facade`, `facade-support`, `support-closure`, `backdrop`: C++ presentation only.
