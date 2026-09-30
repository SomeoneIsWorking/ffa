---
id: C123
kind: claim
status: holds
created: 2026-08-30
tags: love,equipment,combat,resistance,menu,S010,S016
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/player_combat.lua, love/game/inventory.lua
---

## Claim

FFA equipment combat projections use current weapon offset-`$d` AP and offsets `$b/$c` attack masks,
current helm/armor offset-`$d` DP, while `getEquippedElementalResistances` reads the current armor
offset-`$c` mask twice and therefore ignores helm resistance.

## Evidence

The byte-identical bank02 getters at `$6dcc-$6df3` and bank00 `getEquippedElementalResistances` at
`$3dd3-$3ddd` ground the fields and the armor-twice behaviour.

## What would falsify it

A corrected byte-identical disassembly or live trace shows helmet resistance contributes, equipment
fields use different offsets, or the native projection leaves any combat projection stale after
selection, stat change or load.

## LÖVE status

`love/game/player_combat.lua` owns the one projection: `refresh` derives AP/DP/attack masks and the
armor-only resistance mask, `refresh_from_inventory` re-derives it from the authoritative equipped
IDs and rejects a category-corrupt loadout. `love/selftest.lua` asserts the decoded starting loadout
(AP 6, DP 6, weapon ID 1) through `PlayerCombat.from_rom`.

Restored unverified: the Silver-armor projectile-resistance case and the equipment-selection refresh
have no focused LÖVE selftest yet; issue 0149 records that gap.
