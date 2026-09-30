---
id: 146
title: LÖVE NPC death does not clear the action bytes
status: open
symptom: A defeated NPC keeps its behavior and action-phase bytes, so the retargeted damage-recovery differential diverges on all 168 fatal cases.
tags: love,npc,damage,oracle
created: 2026-09-30
updated: 2026-09-30
state-items: S010,S017
---

## Root cause

`damageNpc`'s killed branch (bank03_npc.asm `03:48fb`) writes `0` to NPC runtime `+4` and `+5` after
`subHPNpc` leaves Z set. In LÖVE, `love/game/target.lua`'s `apply_pending_damage` only *reports*
`defeated`; `love/game/npc_runtime.lua` sets `target.active = not applied.defeated` and the entry is
then retired. Nothing clears `current_behavior`/`action_phase`, so a defeated target still reports
its pre-death pair.

Measured with the ported `love/oracle/npc_damage_recovery.lua` against the live guest: 1,241/1,241
cases run and 1,073 match field for field; all 168 divergences are fatal samples where the guest
reports `behavior/action = 0/0` and LÖVE reports the pre-death pair. Every non-fatal case matches.

## Required resolution

Own the defeat transition in one place — `Target:apply_pending_damage` clearing `current_behavior`
and `action_phase`, composed by `NpcRuntime:tick` — then restore
`tools/check_npc_damage_recovery_oracle.py` retargeted at the runner (producer
`love-native-npc-damage-recovery`) and register its `--selftest`. Acceptance: 1,241/1,241 exact with
the mutation rejected.
