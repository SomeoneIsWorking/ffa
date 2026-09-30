---
id: C118
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,progression,reward,S010,S016
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_death_rewards.lua, love/game/progression.lua, love/game/npc_runtime.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA reward-class NPC death adds independently randomized XP and gold before one chest roll.

## Evidence

Byte-identical bank03 `processNpcDeath` at `$480a` gates live collision classes `$90`/`$10`, reads
stat-row offsets `+$0c`/`+$0d`, calls `add12_5rnd_bank3` and `addXP`/`addMoney` independently, then
calls `getRandomByte` once and tests its low three bits.

## What would falsify it

A byte-identical build or live guest death uses a different eligibility class, reward field, bonus
arithmetic, RNG order/count, saturation result, or repeats a reward for one runtime object.

## Re-confirmed 2026-09-30

Instrument I038 retargeted to the LÖVE host: `love/oracle/npc_death_reward.lua` drives
`love/game/npc_death_rewards.lua` through `love/game/progression.lua`, `love/game/random.lua`,
`love/game/death_chest_conversion.lua` and the roster, and
`tools/check_npc_death_reward_oracle.py` matches 4/4 live guest cases exactly (normal and saturated
rewards, miss, matching-slot and default-slot-zero chest selection, five ordered RNG results, slot
reuse, chest initialization, open-script slot, and final RNG state) and rejects its mutation.
