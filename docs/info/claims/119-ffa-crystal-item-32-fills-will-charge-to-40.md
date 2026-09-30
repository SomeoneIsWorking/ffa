---
id: C119
kind: claim
status: holds
created: 2026-08-30
tags: love,item,will,ffa
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/item_effects.lua, love/game/will_charge.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA Crystal item `$32` fills Will charge to `$40` without changing the separate Will subpoint.

## Evidence

After the byte-identical ROM gate, bank02 `itemsListCrystal` contains only `$32` and
`doSpellOrItemEffect_notBuff` routes a match to bank00 `setWillBarMax`. That routine writes `$40`
only to `wWillCharge` before presentation calls; it never addresses `wWillChargeSubPoint`.

## What would falsify it

A byte-identical disassembly change or a live guest trace shows Crystal uses another item ID, writes
a Will value other than `$40`, or changes `wWillChargeSubPoint` as part of `setWillBarMax`.

## Re-confirmed 2026-09-30

Instrument I039 retargeted to the LÖVE host: `love/oracle/consumable_item.lua` drives
`love/game/item_effects.lua` and `love/game/will_charge.lua` from the real ROM item record;
`tools/check_consumable_item_oracle.py` matches all three Crystal cases and the adjacent non-Crystal
control exactly (subpoints 0, 23, 255 preserved; `$33` takes no effect) and rejects a subpoint
reset. `love/game/player_effects_selftest.lua` covers the consumption path independently.
