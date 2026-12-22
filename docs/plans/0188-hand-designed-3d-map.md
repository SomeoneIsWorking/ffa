---
id: 188
title: A hand-designed 3D overworld that reads as FFA, starting at the hut and the waterfall
status: in-progress
created: 2026-12-22
state_items: S005, S015
---

## Request

Asked for in October 2026 and again on 2026-12-22, when the user wanted a fresh attempt by a separate
agent after judging that the October one could not do it. Reworded:

- A 3D world that is a believable, playable place and is recognisable as FFA at once: FFA's pixel art and
  colours on every surface, seen as a miniature diorama (tilt-shift, raised three-quarter camera, ~58°).
- Colour is a switch between Game Boy shades and palettes authored by hand. DX is inspiration only; its
  palettes are never extracted or patched in.
- Cliffs are vertical; there are no ramps.
- The map is tile blocks, one simple shape per (x, layer, z) cell: a cube, a low cube, a wedge cut
  corner to corner (an angled cliff), and a slope from a top edge to the opposite bottom edge (a roof).
  They are geometry carrying FFA's pictures, not voxels. A hut is one wall block and a roof block.
- Heights are read from FFA's picture (row = z - y): a vine or waterfall N tiles long is an N-cell drop,
  and that count is exact. FFA draws one waterfall, not AoM's two tiers.
- AoM is for ideas only and is not to be copied.
- 2026-12-22, while the design was under way: FFA's map does not join up as one place (the waterfall's
  beginning, for one, is missing), so the map needs invention of its own. The user doubted that following
  even AoM's 3D map would settle it, since a one-to-one copy is not wanted either.
- 2026-12-22: the water may be made pretty, beyond what FFA draws.

## What is ruled out

Converting FFA to 3D by rule failed every time and the user expects it always will: rules over FFA's
picture, un-projection, geometry derived from AoM, automatic rock fill (see issue 0187). They gave rock
in front of the hut, a waterfall with no source, pits and teeth. No editor or pipeline in place of a map.
Tools that draw or check a layout someone designed are fine.

## Design

`data/diorama/stages/00-hillside.stage` is the map: a plan of areas with levels, angled cliffs, climbs,
falls, huts and plants, with its reading of FFA's picture and its decisions written at the top. It covers
map $00 rooms x 6-8, y 3-5, the area that does hold the hut, the vines and the waterfall.

- The hill obeys row = z - level exactly: ledges at 6, 5, 4, 2, 2 and 0 over a landing at 0, and all
  nine vines in view (6, 4, 2, 1, 3, 3, 2, 2, 3 tiles) agree, as does the 12-tile fall.
- Invented: a highland lake behind the hut that feeds the fall; a rock ridge round it; a two-high step
  with stairs in the south-east meadow, because two of FFA's vines put its two ends at -1 and -3, with a
  two-high fall in the narrow river beside it; a bank wall below the landing.
- Changed: the desert is one level with a nearly straight south edge, so the cliffs behind the ledges
  are taller than FFA draws them.
- Actors keep FFA's own picture coordinates and the stage places them in 3D (`Stage:lift`), so walking,
  triggers and spawns stay FFA's. The walked ground agrees with FFA's collision in all but 6 of 720 cells.

## Phases

1. Read FFA's picture and decide what each part is. Done.
2. Design the areas and heights by hand in a tracked file. Done.
3. Render at the game's camera, review as a player would, fix. Done
   (`tools/capture_scene.py hill-whole hill-hut ...`).
4. In the game, with the player walking it. Done: the New Game spawn stands in its meadow, and
   `love/app/hillside_walk_selftest.lua` climbs to the hut.
5. Show the user one result beside FFA's picture; take corrections as design facts, below.
6. Extend outwards room by room, replacing the AoM-drafted rooms. South first, (7,6) and (8,6): until
   then, leaving the hillside cuts to the old world's look, and its south edge walks off the step beside
   the stairs. The `seam` and `join` lines of the stage go as its neighbours are replaced.

## Review notes, 2026-12-22 (another agent's, not the user's)

- Enemies started on the river bank with their bodies over the water. Fixed: on a stage a random spawn
  passes FFA's own test of the object's lower half (`love/game/room_spawn_placement.lua`).
- Rock tops and faces looked alike. Fixed: tops are a shade lighter, with a dark edge above a drop.
- The south-west trees stood on flat ground. Fixed: low ledges with a front cliff, as FFA draws them.
- The hut's one-block wall is squashed by the camera. Proposed to the user, not applied: a wall about
  1.9 blocks high, which shows FFA's door at its full height.

## The user's corrections

None yet.
