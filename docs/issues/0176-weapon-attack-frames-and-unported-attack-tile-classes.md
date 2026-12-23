---
id: 176
title: Weapons launch only the sword frame, and two attack-tile classes and item hit damage are unported
status: resolved
symptom: The Axe, Sickle, Chain and Morning Star swing the sword's attack frame, so they cut no trees, bushes or grass; a chain post or a script tile refuses by name; a Mattock hit on an NPC raises an error.
tags: love,combat,attack,tiles,S007
created: 2026-10-09
updated: 2026-12-23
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

## Resolution (2026-12-23)

`AttackAssets.decode_animation_set` decodes every frame attackFrames `01:5E1D` points at, with its own pictures, and the frame of each
weapon and item; `love/app/attack_launch.lua` picks by the equipped weapon at the press. Function states 02 and 04-07, the frame started
beside another, the flying sword and its return, the spin and the homing fire run in `love/game/active_attack.lua` and
`love/app/player_attack.lua`; `love/app/attack_effects.lua` has the chain's pull, the tile script and Ice's snowman. An item that swings
(the Mattock) hits with the weapon's power and its own elements. `tools/check_player_attack_oracle.py` still agrees on 355 cases and
4,367 ticks; `love/app/player_attack_selftest.lua` plays all of it through the App.

Found on the way: an NPC's recoil ran its timer every tick instead of every time its behaviour delay ran out (`03:404A`), so a slow NPC
recovered about ten times too soon, and it was never pushed back (`03:4118`). Both are as the guest has them now.

Departures, on purpose: the flying sword brings the player back to exactly where it left (FFA can stop a few pixels past, where the
authored world may have no floor), and Ice only wounds a boss (FFA would take a part of it out of the object table and leave a fight
that nothing ends).
