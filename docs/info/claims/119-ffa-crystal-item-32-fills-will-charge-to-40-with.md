---
id: C119
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,will
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect_notBuff, third_party/FFA-Disassembly/src/bank00.asm#setWillBarMax, godot/game/will_charge.gd#fill, godot/game/item_effects.gd#resolve_consumable, godot/game/native_player_effects.gd#use_equipped_item, src/app/consumable_item_oracle_main.cpp#observe_case, godot/game/consumable_item_oracle_runner.gd#_run_case, tools/check_consumable_item_oracle.py#compare
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:02:16
---

## Claim

FFA Crystal item $32 fills Will charge to $40 without changing the separate Will subpoint.

## Evidence

After the byte-identical ROM gate, bank02 itemsListCrystal contains only $32 and doSpellOrItemEffect_notBuff routes a match to bank00 setWillBarMax. That routine writes $40 only to wWillCharge before presentation calls; it never addresses wWillChargeSubPoint. Instrument I039 runs the supplied ROM in SameBoy and matches the shipping Godot effect controller 4/4: Crystal fills empty, partial, and already-full charge while preserving subpoints 0, 23, and 255, and adjacent item $33 takes the no-effect route on both sides. Focused production-session coverage separately consumes Crystal through edge-triggered item input after ordinary fixed-tick housekeeping.

## What would falsify it

A byte-identical disassembly change or a live guest trace shows Crystal uses another item ID, writes a Will value other than $40, or changes wWillChargeSubPoint as part of setWillBarMax.

## Re-confirmed 2026-09-04

Post-landing audit of commit af2fdb1: instrument I039 rebuilt the ROM byte-identically and matched
4/4 live SameBoy/shipping-Godot effect cases. Crystal filled empty, partial, and already-full charge
to `$40` without changing subpoints 0, 23, or 255; adjacent item `$33` produced no effect on either
side. The live mutation reset the partial subpoint and was rejected, and the complete repository
gate passed with the committed oracle implementation.

## Re-confirmed 2026-09-04

The generalized I039/I040 live supplied-ROM oracle remained exact for all three Crystal cases and its negative control after the oracle refactor.
