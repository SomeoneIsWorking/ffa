---
id: C120
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,buff,timer
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect, third_party/FFA-Disassembly/src/bank02_player_menus.asm#jp_02_71fb, third_party/FFA-Disassembly/src/bank00.asm#playerHousekeeping, godot/game/player_stat_buff.gd#apply, godot/game/player_stat_buff.gd#stats_for_save, godot/game/native_player_effects.gd#use_equipped_item, godot/game/level_up_state.gd#handle_input, src/app/consumable_item_oracle_main.cpp#observe_buff_case, godot/game/consumable_item_oracle_runner.gd#_run_stat_buff_case, tools/check_consumable_item_oracle.py#compare
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:02:16
---

## Claim

FFA items $34-$37 share one timed four-stat backup: decoded nibbles add up to 15 with a $63 cap for $258 + 10 times Will-charge ticks, then expiry or level-up restores the backup.

## Evidence

After the byte-identical ROM gate, bank02 itemsListBuff contains $34-$37. getItemOffsetBandCifInList returns record offsets $b/$c; useNectarOrStamina applies their high/low nibbles in Stamina/Power/Wisdom/Will order and applyBuff caps at $63. The effect requires wNectarStaminaTimerNumber=$ff, copies all four stats, and starts a $258 + 10*wWillCharge timer. bank00 playerHousekeeping restores all four backup bytes on expiry, and startLevelUp clears the same active transaction before opening the modal. Instrument I040 compares all four decoded records and effect routes live: each exact boosted state, capped result, timer record, active-replacement refusal, save-time base-stat projection, and clear/restore result matches the shipping Godot owners. Configured owner/controller/level/session tests additionally cover natural expiry, level clear, combat-total refresh, transient load reset, and separate live-state rollback snapshots.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another buff ID, stat-nibble order, cap, duration, overlap policy, save projection, expiry behavior, or level-up behavior.

## Re-confirmed 2026-09-04

I040 matched all four timed buffs across decoded nibbles, caps, timers, replacement refusal, save projection, and clear/restore; the complete 2026-09-04 gate passed.
