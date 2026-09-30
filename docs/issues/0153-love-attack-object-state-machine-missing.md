---
id: 153
title: LÖVE attack owner implements only the normal record-advance path
status: open
symptom: The attack-object function state, steerable motion, the state-3 wrap loop, the seven-slot dispatcher table and the special attack timer have no LÖVE owner.
tags: love,combat,attack,oracle
created: 2026-09-30
updated: 2026-09-30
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
