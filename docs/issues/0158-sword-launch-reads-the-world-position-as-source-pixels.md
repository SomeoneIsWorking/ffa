---
id: 158
title: The sword launch reads the authored world position as source pixels
status: resolved
symptom: Pressing attack with the player at a non-integer authored x (e.g. one 1/16 step east of the New Game spawn) raises "attempt to index local 'candidate' (a nil value)" in love/game/active_attack.lua, and App:update fails.
tags: love,attack,combat
created: 2026-10-08
updated: 2026-10-09
state-items:
---

## Reproduction

`love/app/attack_launch_selftest.lua` presses Z through `App:update` at two fractional authored x:
one pixel east of the New Game spawn on map $00 (x = 77.0625, source (113,72)), and Topple's arrival
0E(0,1) x = 7.5 (source (120,112)) after `love/app/room_touch_selftest.lua`'s walk-in route. On the
previous tree both raise "attempt to index local 'candidate' (a nil value)" at
`love/game/active_attack.lua:416`.

## Cause

`love/game/active_attack.lua:ActiveAttack:_apply_record` computed the record destination as
`AttackPlacement.candidate(self.source_position, record)`, where `self.source_position` was the
authored world position `App:start_attack` passes in, not the player object's source pixels. The
attack table had no projection of its own: `AttackRuntime` re-projected the anchor through
`Terrain:source_pixel_position` for its collision preflight and scan, but the slot's own destination
read world x and the floor height as source X/Y. `candidate` accepts only whole bytes, so a
fractional x returned nil; at a whole x the slot was misplaced.

## Guest rule

attackObjectFunctionNormal (`01:5538`-`01:556a`) adds the record's offsets to `getPlayerY`/`getPlayerX`,
the player object's byte Y/X, and moves the slot by the difference from its own Y/X. Object
coordinates are bytes moved by whole pixels, and the player steps one 1/16 lattice step per pixel,
so an authored lattice position maps exactly to one source pixel and no other position has a guest
coordinate.

## Resolution

- `Terrain:source_pixel_position` (love/world/terrain.lua) is the one authored-to-source mapping. It
  maps a lattice position exactly and now refuses a position between lattice points instead of
  rounding it. Instrumenting every call across `luajit love/selftest.lua` found no off-lattice input.
- `AttackRuntime:begin` projects the player's position once through its configured source projector
  and hands the slot both the authored anchor and the player's source Y/X. The slot's records, its
  follow-up launch, the collision preflight and the scan all read that Y/X. The player does not move
  while a slot is live, so the launch value is what `getPlayerY/X` returns on every later record.
- Sweep of consumers that converted on their own, all now through the owner:
  `love/game/npc_actor.lua` (its private `source_pixels`), `love/game/npc_projectile.lua`'s
  free-direction decode (absolute map pixels, now the projectile's and player's source Y/X),
  `love/oracle/npc_damage_recovery.lua`, and the test fakes in `room_story_player_step_selftest`,
  `chest_session_selftest`, `npc_actor_runtime_selftest`, `npc_action_family_selftest` and
  `love/oracle/npc_action.lua` (whose `TERRAIN` local was misspelt). Touch probes, the shield
  contact, room rosters, chests, story steps and death chests already used the owner.
- `ActiveAttack:begin_in_slot` had no caller and was removed.

## Tests

- `love/app/attack_launch_selftest.lua`: both swings launch, record 0 lands at the player's Y/X plus
  its offsets ((103,64) on map $00, (136,123) in Topple) and the swing finishes. Fails on the previous
  tree with the crash above.
- `love/selftest.lua` pins the owner: (17.5, 15.0625) is (120,113); x 17.53 or z 15.01 is refused.
- The npc_action, npc_damage_recovery, player_attack, player_shield_contact and npc_death_reward
  oracles still agree with the guest.

## Remaining

- Resolved: `runtime_pixels_to_authored` is gone. The fault was in the owner, not the copy:
  `Terrain:position_from_source` returned the presentation position (`project_position` adds a
  source-projected support's level to z), while the copy returned the map-space position `floor_at`
  reads. The owner is now the exact inverse of `source_pixel_position` in map space, and death
  chests and chest sessions call it (`love/app/room_session_selftest.lua` long-cliff case: (152,72)
  in (7,5) is (79.5, 3, 44.5) and round-trips; it fails on the old owner).
- `room_spawn_coordinates.lua:to_authored` still maps spawn tiles to positions on its own.
- `AttackPlacement.place` takes its own projector and has no product caller.
