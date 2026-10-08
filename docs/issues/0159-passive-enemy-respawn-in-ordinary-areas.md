---
id: 159
title: Passive enemy respawn in ordinary areas
status: resolved
symptom: An ordinary area emptied of enemies stays empty while the player remains in it; enemies come back only by leaving and re-entering.
tags: love,room,npc,enhancement
created: 2026-10-08
updated: 2026-10-08
state-items:
---

## Design

A port enhancement, not guest behaviour. In an ordinary area each enemy the area's activation
spawned comes back after it dies, at its own spawn point, once that point is at least
`RESPAWN_DISTANCE = 6` world units (Euclidean on x/z) from the player. A quest area, one whose
all-enemies-defeated script does something (`Scripts.runs_story`), never refills.

- The spawn point is the activation's own spawn request: type, source tile and authored position
  chosen by `room_spawn_transaction.lua` under `room_spawn_placement.lua`. A random-location spawn keeps
  the tile its activation drew; the respawn does not redraw it, and no count is rolled (one respawn per
  death). The placement's player-proximity rule (4 source tiles) is always met at 6 units, and the
  terrain rule already accepted that tile, so neither is re-run.
- The respawned entry is built exactly like an activation spawn: `RoomRoster.source_entry` then
  `Lifecycle:add_source_actor`, whose `NpcRoster.entry_from_assets` draws from the shared random owner.
- One point holds one occupant. It respawns only when its occupant is dead (`active == false`), so a
  live enemy is never duplicated and each death earns one respawn.
- A respawn needs a free object and runtime record (`Lifecycle:can_add_source_actor`); with all eight
  runtime records held, e.g. by death chests, the point waits.
- Story-spawned actors have no activation spawn point and never respawn. Death chests are unaffected.
- Leaving the area still removes its enemies; re-entry still respawns them per activation and the
  cleared-area history.

## Interactions

- Census: a respawned enemy is an ordinary runtime record, so `wNumberOfLivingEnemies` rises with it.
  A second drop to zero answers "all defeated" again, but in an ordinary area that answer runs no
  story and its only effect, setting bit 7 of the history head, is already done, so nothing changes.
  The census port is left guest-faithful.
- Cleared history: passive respawn does not touch it. An area cleared once stays marked even after
  it refills, so returning within the four most recent areas still sets flag 7 and spawns nothing.

## Port

- `love/game/room_passive_respawn.lua` owns the rule and the constant.
- `love/app/room_session.lua` builds it at activation from the roster's requests and entries, and
  `RoomSession:settle_actors` commits each tick's deaths then ticks it; `love/app.lua` calls that in
  place of its own death loop.
- `love/game/room_npc_roster.lua` gained `RoomRoster.source_entry`, now the one builder of a spawn's
  source entry for activation, story spawns and respawn.
- `love/game/room_object_slots.lua` gained `can_allocate_npc`; `allocate_npc` no longer marks an
  object record in use when the runtime table is full.
- Using this seam exposed issue 0160 (a post-activation spawn listed twice), fixed with it.

## Evidence

- `love/game/room_passive_respawn_selftest.lua`: no respawn for a live enemy or while the player is
  5.5 units away; respawn at exactly 6 units at the original point; one per death; waits for a free
  record; none in a quest area.
- `love/app/passive_respawn_selftest.lua` through the shipping App in the start area (7,5), an
  ordinary area with two enemies: a kill through the damage path stays dead for 30 ticks while the
  player is near, returns at its own spawn point and floor once the player moves 6 units away, with
  one runtime entry and one actor per target; after a full clear and refill the history bytes are
  unchanged and a second clear starts no story.
- Before: the App test fails at "the enemy returns at its own spawn point" with the respawn tick
  removed; the owner test fails without the occupant or quest-area checks.
