---
id: 184
title: The terrain's cell rule put feet on a cell edge into the south cell only
status: resolved
symptom: With the Mattock cave re-drafted from AoM's real room placement, the player arriving by script_039c at 0D(0,7) source (136,112) stands on the blocked south wall row and cannot move.
tags: love,world,terrain,collision,S005,S015
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S015
---

## Reproduction

Re-draft the cave (`room_draft.py --map 0d batch 0,5 0,6 0,7`, 0 violations) and promote it, then run
`love/app/cave_route_selftest.lua` with the arrival step north asserted: script_039c places the
player at 0D(0,7) source (136,112), world (8.5, 7.0); the walk north is refused and the player stays
at y 112.

## Guest rule

An object's Y/X byte is its raw OAM anchor: the sprite covers x-8..x+7 and y-16..y-1, so y is the
feet line. `getObjectPositionAndCollisionInfo` 00:0678 gives D = (y>>3)-2, E = (x>>3)-1; the move
branches 00:0716/074B/0783/07BA step D or E by the direction; `checkObjectTileCollisions` 00:18C0
adds 1 to D and tests columns E and E+1 together, only when (x|y) & 7 == 0. FFA therefore tests the
8px row next to the object's lower 8px row, floor(y/8)-1, across its 16px span. The touch probe
(`call_00_1815` 00:1822) and spawn placement (`checkNpcPotentialPlacement` 03:449D) use the same row.
On the SameBoy oracle (`ffa --explore` over `tests/fixtures/ingame.log`, tracing `$067F` and `$18C7`)
all 1301 player probes were 8px-aligned and at the lower row -1/+1 or the left column -1/+1.

## Two frames

The authored mask is AoM's walkable ground (G001), which marks where AoM's player's feet stand. FFA's
lower row is half a cell north of its feet. Applying FFA's row to AoM's mask (`floor(z - 0.5)`) was
tried and rejected: 27 of the 42 authored touch triggers lie on AoM-blocked cells whose only ground is
south of them (every house door in Topple, Wendel, Jadd and map $01, and the cliff cave mouths such as
00(9,6)). FFA fires those touches with the lower row in the door metatile and the feet on the wall's
line; AoM has its door box there and solid wall in the cell (Topple's inn: box `in_2` z 2.4..3.4,
0 of 256 ground samples in cell (7,2)). Making the door cells ground would invent AoM geometry, which
G001 forbids.

## Cause

`love/world/terrain.lua:Terrain:_surface` took the cell `floor(z)`, so feet exactly on a row edge
stood on the south row only. A landing on the line of a south wall (0D(0,7) y 112, the 0E(6,2) draft
y 112) read the wall.

## Resolution

Feet on a row edge stand on both rows of their room (`SupportGeometry.feet_cells`, with the supports'
edge tolerance; `Terrain:feet_cells`, `Terrain:standing_cell`). The ground at the actor's own level
wins, then any ground, then the floor under the point. A step only lands on ground that is, or shares
an edge with, ground the step leaves, so feet on an edge cannot cut a corner. x stays half-open: FFA's x
anchor is the centre of its span, not an edge, and a closed column leaks through corners (0D(0,5)'s
rock doorway). A room seam belongs to the room below (its source y 0). At every 8px-aligned position
FFA's lower-row metatile is one of the feet's cells. Everything goes through this rule: surface and
ground, `floor_for_step`, climbs, story closures, spawn placement, and the drafting probe
(`tools/room_draft_probe.lua` links and climb touches, `room_draft_check.py` per-point cells).

The C++ oracle (`src/world/authored_world_geometry.cpp`) has its own support-based floor and does not
own walkability; it is out of scope.

## Tests

- `love/world/terrain_occupancy_selftest.lua`: eight SameBoy walk probes each land on a cell the feet
  stand on after the move; the south-wall arrival stands and walks north; feet reach a north wall's
  line and no further; no corner cut; a seam belongs to the room below.
- `love/app/cave_route_selftest.lua`: script_039c's arrival steps north, walks through 0D(0,6) to
  0D(0,5)'s rock-closed doorway; the rock stops the player at y 96, where FFA's probe tests its row.
- `love/game/actor_walkability_selftest.lua`: a spawn with its feet in (7,5)'s water strip is refused;
  one on the strip's north edge (FFA probes metatile row 4, land) is placed; an NPC steps onto the edge
  and no further.
- `love/app/authored_reach_selftest.lua`: a node marks the cell its feet stand on.

## Gap

FFA tests a 16px span in x and ANDs both columns; the terrain keeps the feet column. Between 8px grid
points the remake moves per pixel where FFA continues a committed move.
