---
id: 164
title: Actors move on FFA tile collision, not the authored world
status: resolved
symptom: Where an authored room's walkability (now drafted from AoM's collision) differs from FFA's land bits, NPCs and spawns follow FFA's tiles, so an enemy can pass through an authored wall or be kept off authored open floor.
tags: love,world,npc,collision,S005,S010
created: 2026-10-08
updated: 2026-10-09
state-items: S005, S010
---

## Context

The world's walkability and heights are AoM's (G001: AoM is the world-layout authority), drafted per
room by the AoM reference instrument. FFA's per-tile collision words keep their gameplay meanings
but are not a walkability authority.

## Measure first

Over the 61 authored rooms (issue 0161), 1188 of 4880 cells (24%) disagree: 987 are walkable only
in AoM and 201 only in FFA.

## Cause

NPC motion, NPC projectiles, scripted movement and the player already stepped through
`Terrain:floor_for_step` plus the props, with that composition repeated at each call site. Three
paths did not:

- Spawn placement (`love/game/room_spawn_placement.lua`) accepted a tile through
  `map00_tile_collision.lua:object_allows`, the port of checkObjectTileCollisions (`$18c0`).
- Attack objects (`love/game/attack_object_tile_collision.lua`) required both FFA's
  `projectile_allows` and an authored floor.
- The shield push asked the terrain without the props.

The terrain had a second gap: walkability was purely relational. A step is refused only between
unequal levels, so any blocked cell on a walkable neighbour's level was walkable. Levels cannot
fix this. All 2818 AoM-walkable cells sit at whole levels, and so do 1024 of the 2062 blocked
cells. No blocked cell shares a level with a walkable 4-neighbour, so the player never noticed,
but a spawn or attack-object probe dropped onto such a cell found a floor.

## Resolution

- **Terrain.** `love/world/terrain.lua` reads an `x` marker on a level (`x4.5`): the cell keeps its
  floor for presentation, but `ground_at` is nil and `floor_for_step` refuses to land there. A
  higher support over the cell is ground. All 61 rooms carry the marker on exactly the AoM-blocked
  cells. `src/world/terrain_layout.cpp` accepts the marker.
- **One query.** `love/world/walkability.lua` (`floor_for_step`, `ground_at`, `step_query`) is the
  one composition of terrain ground and props. Every actor path, save restore and the shield push
  use it.
- **Collision mode.** `love/game/object_collision_mode.lua` reduces an object's collision byte to
  the only decisions the authored world keeps: mode 0 is free, modes 6 and 7 always block, and
  modes 1-5 ask the world.
- **Spawns and attack objects.** Spawn placement asks `Walkability.ground_at` at the source tile's
  authored position, keeping the guest's 4-tile player-distance rule. Attack objects ask the same
  question at the probe tile's cell centre.
- **Story tile writes.** `love/game/room_tile_mutation.lua` handles sSET_ROOM_TILE (`$B0`) at the
  world owner. A tile that is not FFA open land (`$30` land bits) closes the authored cell
  (`Terrain:set_cell_closed`). An open-land tile lifts the closure. A tile that would open a cell
  the authored world has no ground for is refused loudly, and the art is left unchanged.
- **Removed.** `love/game/map00_tile_collision.lua` had no remaining user and was deleted.
- **Drafter.** The drafter writes the marker. `room_draft_check.py` reports a marker that disagrees
  with AoM, and all 61 committed rooms pass.

## FFA collision classes against the authored world

checkTileCollision (bank00 `$190f`) selects a test from `flags & 7` against the metatile's
attribute word (`wRoomTiles` → metatile attributes):

| Mode | Guest test | Map-$00 users | Authored world |
| --- | --- | --- | --- |
| 0 | passes everything | — | free; no ground test |
| 1 land | `$30` bits per quadrant; `$08` door path via `$19d0`/`$1a00` | most NPCs | `Walkability.ground_at` |
| 2 | needs `$100` | — | ground |
| 3 air | needs `$400` | types `$60`, `$21`, `$44`, `$14` (14 columns) | ground (air semantics lost, 0166) |
| 4 | needs `$200` | — | ground |
| 5 water | `$c0` bits | type `$5e` in room (4,5) | ground (water semantics lost, 0166) |
| 6, 7 | always block | — | blocked |

The other bits of the word are gameplay, not walkability, and the marker does not carry them. Only
the attack-tile class is ported: `love/game/room_tile_mutation.lua` closes a class 1-6 tile that is
not open land when its room is drawn, and `love/game/attack_tile.lua` clears it (0176). The rest are
not ported:

| Bits | Meaning | Guest |
| --- | --- | --- |
| low byte `& 7` with class `$40` | attack-tile class: 1 chain, 2 mattock, 3 mattock with stairs, 4 axe with stump, 5 axe, 6 sickle, 7 runs a script | attackTile jumptable bank01 `$51f2`, from checkProjectileTileCollisions `$18dd` |
| `$08` | door-dependent path | `.land` `$19d0`/`$1a00` |
| `$800` | vine: forces the north-facing pose | bank00 `$0852`, bank01 `$48f2` |
| `$3000` | spike damage amount, or conveyor direction | tileScriptOrSpikeDamage `$1707`, `$17bd` |
| `$4000` | conveyor / sliding | call_00_177e `$17bd` |
| `$8000` | tile script | tileScriptOrSpikeDamage `$1707` |

## Heights and climbs

Actors step by the player's rule: the level stays the same, or the step crosses a climb's guest
path between exactly its two levels. The guest's object collision is flat, so it has no height rule
an actor could lose.

## sSET_ROOM_TILE corpus (map $00)

setRoomTile (`$2400`) writes `wRoomTiles`, so it changes the art and the collision word together.
A room reload restores both; `RoomSession:install_room` redraws the entered room from the ROM.

- Room (7,3) has 165 writes. All are in script_03e8, the tower-sinking event (bank0E `$4fae`). The
  final state turns cells x3..7, y0..2 to blocked or half tiles (`$09`/`$55`/`$0a` `$0400`,
  `$19`/`$1a` `$0410`, `$54` `$0400`) and (5,2) to `$2e` (`$8430`: open land plus the tile-script
  bit, an entrance). AoM has the whole area walkable at level 4, so the writes close those cells and
  reopen (5,2).
- Room (7,0), which is not authored, has one write: `$46` `$0400` → `$4b` `$8530`. This opens a
  passage. When the room is authored, its cell must be authored walkable, or the write is refused.

## Spawn placement, before and after

The measurement used a fixed seed, the player at the room centre and New Game flags
(`scratch/actor-world/spawn_measure.lua`):

- **Totals.** 112 actors were placed before and 112 after.
- **Actors on AoM-blocked cells.** 27 before, 2 after. The 2 left are fixed (non-random) spawns,
  which the guest does not check: (2,7) type `$0b` at tile (10,9) and (6,7) type `$71` at tile
  (6,12).
- **Rooms changed.** 29 of 61.
- **Room (5,3)** is entirely AoM-blocked, so its random placement is refused after 256 attempts.
  The player cannot stand in it.
- **Single-tile verdicts.** In (7,5), type `$10` tile (2,8) is FFA-allowed and lands on AoM water;
  it is now refused. Tile (2,2) is FFA-blocked and is AoM ground; it is now accepted.

## Tests

- `love/game/actor_walkability_selftest.lua` uses the real terrain and ROM. It covers the marker, the
  (7,5) placement verdicts, NPC steps beside the water strip, and the tile-write closures and
  refusal. On the previous tree, placement accepted (2,8) and refused (2,2), and the parser refused
  `x`.
- `love/game/attack_object_tile_collision_selftest.lua` covers same-level blocked ground and props.
- `ffa_authored_terrain_tests` failed 5 of 48 on the marked data with the old C++ parser, and now
  passes 48 of 48.
- `tools/room_draft.py --selftest` covers marker writing and the missing-marker violation.

## Open questions

- 0166: the air and water modes and the gameplay bits have no authored-cell mapping.
- 0167: room-setup gating starts room (7,3)'s tower-sinking story at New Game.
- Fixed spawns are unchecked in the guest. The two on AoM-blocked cells stand where the authored
  world has no ground.
- Closures and story art writes outlive a room reload, while the guest resets both on reload.
