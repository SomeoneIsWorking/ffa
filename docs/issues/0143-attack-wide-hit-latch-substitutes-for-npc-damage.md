---
id: 143
title: Attack-wide hit latch substitutes for NPC damage recovery
status: resolved
symptom: The native runtime permits only one target hit per attack; it lacks source NPC recovering collision class and knockback/damage timing, so removing the latch alone would cause repeated per-tick hits.
tags: love,combat,npc,damage,S016
created: 2026-09-05
updated: 2026-09-30
---

## Root cause

Source-grounded audit, not a live parity result: standing state3 `$53bd` reaches placement `$556a`,
`moveGridlessObject $08d4`, `moveObject $0961/$0988`, bank02 collision scan `$4244`, main collision
dispatch `$42a5`, bank03 enemy collision `$4641`, weapon collision `$46f0`, and `processHitNpc $4a26`.
The scan stops at the first nonzero response, not the first hit across an entire attack.

`processHitNpc $4a26-$4a38` changes a hit enemy's collision high nibble to `$10` (exact `$a9` is
exempt). Main collision dispatch rejects class `$10`, allowing later scans to reach another enemy.
Shield/element immunity instead clears pending damage and returns `$40` at `$47eb-$47fc`, ending
that scan without normal recovery. The former native `last_hit_target >= 0` prevented every later
scan, and `CombatResolver.ATTACKABLE_TARGET_CLASSES` incorrectly accepted `$10` for this dispatch.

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

The former `love/game/target.lua` timer applied pending damage at the next due update and lacked saved
speed `+$09`; the former roster did not refresh collision flags during ordinary snapshot sync.

## Implemented boundary

`love/game/damage_reaction.lua` now owns source hit/recovery transitions; the actor applies snapping before
collision-direction selection and publishes HP/class/direction changes through the live roster.
`love/game/target.lua` stores saved speed and only advances cadence, without applying damage implicitly.
The differential compares 1,241 isolated guest/native cases. The attack-wide latch is removed;
source placement events are separate from retained graphics. Shield, elemental immunity, and AP<=DP
consume a scan without starting recovery or advancing damage RNG. Hit SFX reach the audio owner.

The production standing-sword test exercises launch hit7, placement hit8 on frame4, waiting without
extra hit events, delayed HP, and re-hit after restoration. The source action differential also
compares 528 cases / 37,760 ticks: step stride comes from the real spawn argument independently of
behavior cadence, and profile terminals retain their explicit collision-restoration call. Ordinary
completion must not restore flags. Authored floor continuity remains a separate physical invariant.

## Required discriminator

Use two ordinary `$90` enemies and one retained stationary sword. Compare successive source
placement collisions: first enemy enters `$10`, second becomes hittable without restarting the
attack, first rejects hits during recovery, then becomes hittable after restoration. Include
`$2d/$2c`, decrement crossing, zero/underflow, shielded first candidate, and delayed HP application.
Keep collision scans at source placement updates: the former native retained probes ran even between
those updates. Deleting only the attack-wide latch would therefore create per-tick repeated damage.

Remaining: run the complete guest attack-placement/multi-NPC collision sequence against that native
standing-sword discriminator. Current live recovery samples stop before action dispatch; the
separate action differential supplies movement evidence, not that complete chain. Issue #121 and
The source rules cover directional shields; `native-attack-collision` and S016 remain partial.

## LÖVE product status (2026-09-30)

`love/game/damage_reaction.lua` owns the hit reaction, but the defeat transition and the multi-NPC placement scan chain are unproven: issues 0146 and 0153.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py` are the gate over this entry.


## Resolution (2026-10-04) — the latch was redundant, and removing it was correct on the guest's evidence

`hit_targets` in `attack_runtime:_apply_hit` stood in for the guest's recovery transition. Two existing
owners already did that work: `DamageReaction.begin` writes the `$4a2f-4a35` recovering class `$10`, and
`Combat.ATTACKABLE_TARGET_CLASSES` already excludes it. So the latch was **redundant** — and it was also
the only thing stopping the hit scan from reaching later enemies, which is a behaviour difference, not a
cleanup.

Root cause of that difference: the scan ran **every tick**, while the guest's runs at **placement
frequency** (`bank00 $0938`). `_scan` now fires once per record application. The `$47eb`
immunity-without-recovery path in `_apply_hit` is deliberately left intact — that one *is* the guest's
`.immune`, which clears pending damage, plays SFX `$15` and returns `$40` **without** recovering.
