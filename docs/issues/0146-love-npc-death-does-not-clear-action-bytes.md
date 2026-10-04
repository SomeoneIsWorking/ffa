---
id: 146
title: LÖVE NPC death does not clear the action bytes
status: resolved
symptom: A defeated NPC keeps its behavior and action-phase bytes, so the retargeted damage-recovery differential diverges on all 168 fatal cases.
tags: love,npc,damage,oracle
created: 2026-09-30
updated: 2026-10-04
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

## Resolution (2026-10-04)

The issue's framing named the wrong routine, and finding that was the substantive result.
**`processNpcDeath` (bank03 `$480a`) does not clear the action bytes.** It runs after the clear and
only performs the reward transaction and `destroyNPC`. The clear is `damageNpc`'s `.killed` branch
at bank03 `$48fb` (`ld DE,$0004 / ld A,$00 / ld [HL+],A / ld [HL+],A`), which runs after `subHPNpc`
writes the HP word and leaves Z set.

Neither `love/game/npc_death_rewards.lua` (the XP/gold/chest RNG transaction) nor
`love/game/room_npc_lifecycle.lua` (slot release and chest creation) is therefore the owner; the
write precedes both. The fix went into `Target:apply_pending_damage`, the owner that already performs
the pending-damage read, the HP write and the kill decision.

The guard is `defeated and damage ~= 0`, because `.zeroDamage` (bank03 `$48f2` — a marked word with
zero damage in its low fifteen bits) reaches no HP write and therefore no zeroing; verified against
`$414b/$414d/$414e call NZ,damageNpc`.

`tools/check_npc_damage_recovery_oracle.py` is restored and exits 0 at **1,241/1,241 cases exact**
(144 `processHitNpc` entries, 1,097 `npcRunBehavior` ticks; 1,093 due recoveries, 349 damage
applications of which 168 fatal), rejecting 11 injected mutations and 16 malformed traces. With
`love/game/target.lua` reverted to HEAD it exits 1 at 168/1,241, so the gate can fail.

Carried forward: `.zeroDamage` and the multi-hit `$8000`-marked records are covered only by the unit
selftest, because the corpus's initial HP is always 8.
