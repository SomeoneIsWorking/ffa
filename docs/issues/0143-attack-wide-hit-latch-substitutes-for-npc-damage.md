---
id: 143
title: Attack-wide hit latch substitutes for NPC damage recovery
status: open
symptom: The native runtime permits only one target hit per attack; it lacks source NPC recovering collision class and knockback/damage timing, so removing the latch alone would cause repeated per-tick hits.
tags: godot,combat,npc,damage,S016
created: 2026-09-05
updated: 2026-09-05
---

## Root cause

Source-grounded audit, not a live parity result: standing state3 `$53bd` reaches placement `$556a`,
`moveGridlessObject $08d4`, `moveObject $0961/$0988`, bank02 collision scan `$4244`, main collision
dispatch `$42a5`, bank03 enemy collision `$4641`, weapon collision `$46f0`, and `processHitNpc $4a26`.
The scan stops at the first nonzero response, not the first hit across an entire attack.

`processHitNpc $4a26-$4a38` changes a hit enemy's collision high nibble to `$10` (exact `$a9` is
exempt). Main collision dispatch rejects class `$10`, allowing later scans to reach another enemy.
Shield/element immunity instead clears pending damage and returns `$40` at `$47eb-$47fc`, ending
that scan without normal recovery. Native `last_hit_target >= 0` prevents every later scan, and
`CombatResolver.ATTACKABLE_TARGET_CLASSES` incorrectly accepts `$10` for this source dispatch.

The missing reaction spans existing actor and target owners:

- `$4a43-$4a68`: behavior below `$20` snaps position, clears behavior/action, saves speed `+$02`
  into `+$09`, sets speed1 and timer`+$08=$3c`, and applies collision direction. Behavior at least
  `$20` only receives the timer after collision-class mutation.
- On a due behavior update `$404a-$405b`, current speed reloads behavior delay and supplies the
  decrement to `npcDamageKnockback $4107`.
- Above `$2c`, recovery selects behavior5 when idle and decrements. Equal `$2c` or crossing below
  enters `$4153-$418a`: restore/clear saved speed, reverse direction, decrement by the previously
  captured speed, and apply marked pending damage.
- Zero/underflow `$4125-$4152` clamps the timer, restores the source NPC_DATA collision high nibble
  (record pointer `+$12`) while preserving the live low nibble, and applies remaining pending damage.
- `damageNpc $48d7-$4905` clears pending damage before HP subtraction and clears behavior/action
  on death.

`native_npc_actor.gd` already owns live collision flags, direction, position, and behavior/action;
`target_state.gd` owns timer/delay/current speed/HP/pending damage, but lacks saved speed `+$09`.
Its `tick_behavior_timer` currently applies pending damage on the next due update, not this source
threshold/expiry lifecycle. Roster snapshots already propagate actor runtime collision flags.

## Required discriminator

Use two ordinary `$90` enemies and one retained stationary sword. Compare successive source
placement collisions: first enemy enters `$10`, second becomes hittable without restarting the
attack, first rejects hits during recovery, then becomes hittable after restoration. Include
`$2d/$2c`, decrement crossing, zero/underflow, shielded first candidate, and delayed HP application.
Keep collision scans at source placement updates: native retained probes currently run even between
those updates. Deleting only the attack-wide latch would therefore create per-tick repeated damage.

Related but insufficient evidence: issue #121 and claim C125 cover directional shields; the
`native-attack-collision` frontier and S016 remain partial. No live discriminator has run yet.
