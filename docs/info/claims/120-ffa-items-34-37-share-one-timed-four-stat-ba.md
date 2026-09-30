---
id: C120
kind: claim
status: holds
created: 2026-08-30
tags: love,item,buff,timer,ffa
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/stat_buff.lua, love/game/item_effects.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA items `$34-$37` share one timed four-stat backup: decoded nibbles add up to 15 with a `$63` cap
for `$258 + 10` times Will-charge ticks, then expiry or level-up restores the backup.

## Evidence

After the byte-identical ROM gate, bank02 `itemsListBuff` contains `$34-$37`.
`getItemOffsetBandCifInList` returns record offsets `$b/$c`; `useNectarOrStamina` applies their
high/low nibbles in Stamina/Power/Wisdom/Will order and `applyBuff` caps at `$63`. The effect
requires `wNectarStaminaTimerNumber=$ff`, copies all four stats, and starts a
`$258 + 10*wWillCharge` timer. bank00 `playerHousekeeping` restores all four backup bytes on expiry,
and `startLevelUp` clears the same active transaction before opening the modal.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another buff ID, stat-nibble order,
cap, duration, overlap policy, save projection, expiry behavior, or level-up behavior.

## Re-confirmed 2026-09-30

Instrument I040 retargeted to the LÖVE host: `love/oracle/consumable_item.lua` drives
`love/game/stat_buff.lua`, `love/game/item_effects.lua` and the durable save projection;
`tools/check_consumable_item_oracle.py` matches all four buff cases across decoded nibbles, the
`$63` cap, four Will-scaled durations, the one-active replacement refusal, save-time base stats and
clear/restore, and rejects a changed duration. `love/game/player_effects_selftest.lua` covers
natural expiry independently.
