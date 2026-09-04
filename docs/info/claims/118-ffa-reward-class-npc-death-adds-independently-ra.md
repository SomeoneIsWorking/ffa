---
id: C118
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,progression,reward,S010,S016
depends: godot/game/npc_death_rewards.gd#apply, godot/app/native_npc_roster.gd#tick, godot/game/session_self_test.gd#_run_real_session, src/app/npc_death_reward_oracle_main.cpp#observe_case, godot/game/npc_death_reward_oracle_runner.gd#_run_case, tools/check_npc_death_reward_oracle.py#compare
reconfirmed: 2026-09-04
verified_at: 2026-09-04 14:56:08
---

## Claim

FFA reward-class NPC death adds independently randomized XP and gold before one chest roll

## Evidence

Byte-identical bank03 `processNpcDeath` at `$480a` gates live collision classes `$90`/`$10`,
reads stat-row offsets `+$0c`/`+$0d`, calls `add12_5rnd_bank3` and `addXP`/`addMoney`
independently, then calls `getRandomByte` once and tests its low three bits. Native focused tests
cover exact arithmetic, saturation, ineligible no-RNG behavior, malformed input, and production
one-shot Rabite dispatch. Instrument I038 additionally compares four live Chibidevil transactions
between the guest routine and shipping roster, including all reward/spawn RNG results and final state.

## What would falsify it

A byte-identical build or live guest death uses a different eligibility class, reward field, bonus arithmetic, RNG order/count, saturation result, or repeats a reward for one runtime object.

## Re-confirmed 2026-09-04

Instrument I038: byte-identical processNpcDeath and the shipping Godot roster match 4/4 Chibidevil cases across normal/saturated rewards, miss, selected/default chest slots, five RNG results, slot reuse, chest initialization and selected open-script index, nearest tile, and final RNG state; mutation and 3/4 denominator selftests reject.
