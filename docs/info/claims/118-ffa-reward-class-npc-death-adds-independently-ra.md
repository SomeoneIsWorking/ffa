---
id: C118
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,progression,reward,S010,S016
depends: godot/game/npc_death_rewards.gd#apply, godot/app/native_npc_roster.gd#tick, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-08-30
verified_at: 2026-08-30 06:47:08
---

## Claim

FFA reward-class NPC death adds independently randomized XP and gold before one chest roll

## Evidence

Byte-identical bank03 `processNpcDeath` at `$480a` gates live collision classes `$90`/`$10`,
reads stat-row offsets `+$0c`/`+$0d`, calls `add12_5rnd_bank3` and `addXP`/`addMoney`
independently, then calls `getRandomByte` once and tests its low three bits. Native focused tests
cover exact arithmetic, saturation, ineligible no-RNG behavior, malformed input, and production
one-shot Rabite dispatch.

## What would falsify it

A byte-identical build or live guest death uses a different eligibility class, reward field, bonus arithmetic, RNG order/count, saturation result, or repeats a reward for one runtime object.

## Re-confirmed 2026-08-30

Reconfirmed after implementation: five focused death-reward checks, 75 production-session checks, 43 configured Godot tests, byte-identical ROM gate with 10,795 symbols, both live oracles, 49/49 CTest, 16/16 app selftests, and 56 translation units under aggregate clang-tidy all pass.
