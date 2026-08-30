---
id: 115
title: Port FFA NPC death XP and gold reward transaction
status: resolved
symptom: Native NPCs become inactive at zero HP but award no decoded experience or gold and do not consume processNpcDeath's reward RNG sequence.
tags: godot,npc,death,progression,reward,S010,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

`FfaNativeNpcActor` stops a zero-HP actor after deferred damage, but the roster/session boundary drops FFA's `processNpcDeath` transaction. The decoded stat row already contains XP and gold; no owner applies their independent 0–12.5% random bonuses or preserves the following 1-in-8 drop roll.

## Evidence target

Ground eligibility, arithmetic, RNG order, XP/money saturation, and one-shot dispatch in byte-identical bank03 `processNpcDeath` plus production-session tests. Keep chest conversion explicitly separate until the native room-spawn-slot owner exists.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Claim C118 grounds processNpcDeath eligibility, live collision flags, stat-row XP/gold fields, independent random bonuses, saturation, and the following chest roll. FfaNpcDeathRewards and NativeNpcRoster now dispatch that transaction once per runtime object; five focused checks, 75 production-session checks, and the complete repository gate pass. Live death-reward differential and successful-roll chest conversion remain explicit re-partial frontier gaps.
