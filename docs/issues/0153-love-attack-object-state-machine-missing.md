---
id: 153
title: LÖVE attack owner implements only the normal record-advance path
status: resolved
symptom: The attack-object function state, steerable motion, the state-3 wrap loop, the seven-slot dispatcher table and the special attack timer have no LÖVE owner.
tags: love,combat,attack,oracle
created: 2026-09-30
updated: 2026-10-04
state-items: S010,S014,S017
---

## Root cause

The retained guest producer `src/app/player_attack_oracle_main.cpp` writes 355 cases / 4,367 tick
records plus 20 ordinary-lifecycle rows; 2,949 of those ticks are in a non-default function state
(1,596 in state 3, 1,353 in state 8). `love/game/active_attack.lua` has no function-state field and
retires at end-of-records, so:

- the steerable (state 8) path has no owner at all — Ice's frame `$1D` carries one record per
  stream, and the guest's 1,353 ticks are pure `attackObjectFunction08` steering;
- the standing full-Will sword's state-3 8-record/32-tick wrap loop is not modelled, so the attack
  retires at tick 31 where the guest is still active;
- `AttackRuntime:tick` resolves placement twice per tick, where the guest's functions 03/08 call the
  collision seam once per record application and zero on steady ticks;
- the 20 ordinary-lifecycle rows need a seven-slot attack-object table, a dispatcher pass and
  `wMainGameState`, none of which exist;
- the 480-tick special attack timer has no owner.

Issues 142 (launch/continuation publication) and 143 (the multi-NPC placement scan chain) are the
same missing boundary seen from the session side.

## Required resolution

Port the attack-object state owner (function states 1/3/8 with one collision query per record
application), the seven-slot table with its dispatcher pass, and the special timer; then restore
`tools/check_player_attack_oracle.py` retargeted at a `love/oracle/player_attack.lua` runner.
Acceptance: 355/355 cases and 4,367/4,367 ticks exact plus the 20 lifecycle rows, with the seven
shipped state/slot/timer/step/call mutations rejected.

## Resolution (2026-10-04)

The attack-object boundary is ported and differentially verified. `tools/check_player_attack_oracle.py`
exits 0 at **355/355 cases and 4,367/4,367 ticks exact, 20/20 lifecycle rows and 3/3 special-timer
samples**, rejecting 35 injected values including the function state, slot index, speed timer,
program step and placement call count, plus ten self-contradicting guest rows and four malformed
traces. The retained model (`scratch/tests/player-attack-oracle/model.py`) reports 355 cases /
4,722 samples / 0 mismatches against the same trace.

Two product bugs the differential found, both fixed at their root:

- **Retirement does not always clear the program step.** The guest has two exits:
  `.remove_attack_object` (`$54ac`) and `jp_01_5592` call `playerAttackObjectInit` *and* write
  `wAttackFrameSteps[slot] = 0`, while the state-04/05/08 exit `.jr_01_59ca` (`$59ca`) calls
  `playerAttackObjectInit` only. A slot leaving the steering state keeps its step — 850 tick samples
  across 162 cases depended on this.
- **`begin` never applied the first record.** The guest's launch is two calls: `playerUseWeaponOrItem`
  (`$5ba8`) writes the speed timer to 1 and the step to 0, then `$5b3c` calls
  `attackObjectFunctionNormal`, so the launch frame itself runs the speed tick, queries the tile
  seam, uploads the sprite and advances the step — and retires on the spot when the collision is
  refused, which is what restores normal input in that frame.

The table shape also changed to match the guest: `wAttackFrameFunctions` is seven fixed bytes, so a
retired slot stays in the table with its function byte at `$00` rather than being dropped.

Carried forward (both run since 2026-12-23, issue 0176): the state-2 conversion (control bit 2) and the flying sword (control kind 5)
refused by name instead of running, and issue 142's blocked-launch input recovery is not wired into
the session.

## `$5d82` — the third retirement form (2026-10-04)

The function states and special timer above were already ported and differentially exact; the addresses
were verified against the disassembly rather than re-derived. What was still missing is the **third
retirement form**. `destroyObject`'s ordinary fill writes `$ff` over the slot, but `$5d82
playerAttackDestroy` preserves the step while destroying — distinct behaviour, and the form the launch
never reaches on its own. Added as `retire_preserving_step`.

What remains open is the organic corpus: `EXPECTED_ACTIONS` in the reserved guest producer is forced, so
there is still no organically selected action case (see issue 0109).
