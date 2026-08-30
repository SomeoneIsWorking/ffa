---
id: C120
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,buff,timer
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect, third_party/FFA-Disassembly/src/bank00.asm#playerHousekeeping, godot/game/player_stat_buff.gd#apply, godot/game/native_player_effects.gd#use_equipped_item, godot/game/level_up_state.gd#handle_input
---

## Claim

FFA items $34-$37 share one timed four-stat backup: decoded nibbles add up to 15 with a $63 cap for $258 + 10 times Will-charge ticks, then expiry or level-up restores the backup.

## Evidence

After the byte-identical ROM gate, bank02 itemsListBuff contains $34-$37. getItemOffsetBandCifInList returns record offsets $b/$c; useNectarOrStamina applies their high/low nibbles in Stamina/Power/Wisdom/Will order and applyBuff caps at $63. The effect requires wNectarStaminaTimerNumber=$ff, copies all four stats, and starts a $258 + 10*wWillCharge timer. bank00 playerHousekeeping restores all four backup bytes on expiry, and startLevelUp clears the same active transaction before opening the modal. Configured owner/controller/level tests cover all nibble positions, the one-active refusal, exact duration, expiry and level clear; the production real-ROM session verifies Nectar Power 2->17, AP 6->21, $4d8 at full Will, restoration, and transient load reset.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another buff ID, stat-nibble order, cap, duration, overlap policy, expiry behavior, or level-up behavior.
