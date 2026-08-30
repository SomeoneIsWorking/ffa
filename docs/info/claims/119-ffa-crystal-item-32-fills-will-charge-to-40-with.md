---
id: C119
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,will
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect_notBuff, third_party/FFA-Disassembly/src/bank00.asm#setWillBarMax, godot/game/will_charge.gd#fill, godot/game/item_effects.gd#resolve_consumable, godot/game/native_player_effects.gd#use_equipped_item
---

## Claim

FFA Crystal item $32 fills Will charge to $40 without changing the separate Will subpoint.

## Evidence

After the byte-identical ROM gate, bank02 itemsListCrystal contains only $32 and doSpellOrItemEffect_notBuff routes a match to bank00 setWillBarMax. That routine writes $40 only to wWillCharge before presentation calls; it never addresses wWillChargeSubPoint. Focused owner/controller tests reject a reset subpoint, and the production session consumes Crystal through edge-triggered item input and reaches charge $40 after ordinary fixed-tick housekeeping.

## What would falsify it

A byte-identical disassembly change or a live guest trace shows Crystal uses another item ID, writes a Will value other than $40, or changes wWillChargeSubPoint as part of setWillBarMax.
