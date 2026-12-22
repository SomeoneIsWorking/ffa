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

## What is ruled out

Converting FFA to 3D by rule failed every time and the user expects it always will: rules over FFA's
picture, un-projection, geometry derived from AoM, automatic rock fill (see issue 0187). They gave rock
in front of the hut, a waterfall with no source, pits and teeth. No editor or pipeline in place of a map.
Tools that draw or check a layout someone designed are fine.

## Phases

1. Read FFA's picture of map $00 rooms x 6-8, y 3-5 and decide what each part is. (in progress)
2. Design the areas and heights by hand in a tracked file.
3. Render at the game's camera, review as a player would, fix.
4. In the game, with the player walking it.
5. Show the user one result beside FFA's picture; take corrections as design facts, below.
6. Extend outwards room by room, replacing the AoM-drafted rooms.
