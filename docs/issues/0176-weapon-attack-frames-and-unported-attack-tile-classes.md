---
id: 176
title: Weapons launch only the sword frame, and two attack-tile classes and item hit damage are unported
status: open
symptom: The Axe, Sickle, Chain and Morning Star swing the sword's attack frame, so they cut no trees, bushes or grass; a chain post or a script tile refuses by name; a Mattock hit on an NPC raises an error.
tags: love,combat,attack,tiles,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Guest behaviour

attackTile `01:51E1` acts on the class of the tile under an attack object's probe (attribute low
byte & 7, checkProjectileTileCollisions `00:18DD`) only when B = wPlayerAttackAnimationFrame & `$0F`
matches: class 2/3 need 6 (Mattock, Morning Star), 4/5 need 2 (Axe), 6 needs 4 (Sickle), 1 needs 3
(Chain). wEquippedWeaponAnimationType is weaponAnimations `01:5DCD` indexed by wEquippedWeapon - 1
(`01 02 04 03 01 05 02 06 ...`), set on New Game to entry 0 (`00:20C9`) and on every menu selection
(`02:6CBB`).

## Port

`love/game/attack_tile.lua` ports classes 2-6 and refuses class 1 (attackTileChain `01:5214`, the
pull) and class 7 (attackTileRunScript `01:5203`) by name. The App's weapon attack always launches
the sword frame at `$60FF` (attackFrames[1], type 1), whatever weapon is equipped. Items with no
effect list launch their own frame (`PlayerEffects:_use_no_effect_item`); their hit damage on an
NPC is not traced and raises.

## Proper fix

Decode the weapon frame set from weaponAnimations and attackFrames, select it by the equipped
weapon on equip and load as the guest does, and port the chain pull, the tile script and item hit
damage from the disassembly.
