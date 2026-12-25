---
id: 195
title: Handier than the original
status: in-progress
created: 2026-12-23
state_items: S007, S010
---

# 0195: Handier than the original

The user wants the game changed where FFA is fiddly to play. These changes are deliberate departures from the guest; everything not
listed stays as FFA does it.

| what | FFA | here | owner |
|---|---|---|---|
| Same items | each bought item takes a slot of its own | they stack in one slot, up to 99 uses; an old save's are put together on load; the vendor buys one at a time | `love/game/inventory.lua`, `love/game/vendor.lua` |
| Ordinary locked door | opens only with a Key held in hand | "Locked. Use a Key?" Yes / No; Yes spends one use from the pack; with no Key, FFA's "Locked." | `love/app/locked_door.lua` |
| Door with a key of its own (Bone, Bronze) | the key must be held | opens for whoever carries the key, without a question; without it "Locked. Needs a special key." | `love/app/locked_door.lua` |
| Other scripts that ask for an item in hand | the item must be equipped | carrying it is enough; a weapon or armour must still be worn | `love/game/script_events.lua` `_holds_all` |
| Mattock | equipped as the item, then used | a button of its own. It does nothing unless a rock or a secret wall it can break is in front, so a wrong press wastes no use | `love/app/mattock_button.lua` |
| Names in the menu and the shop | FFA's little picture stands before each name | the same: the menu, the shop's lists and the weapon wheel show it, and names stand in line | `love/render/native_menu.lua` |
| Room for gear | twelve pieces, then a chest's gear is refused until some is sold | 48 places, more than the forty pieces the game has; the menu and the shop's selling list scroll; a save with twelve places still loads | `Inventory.EQUIPMENT_CAPACITY`, `love/game/save_codec.lua` |
| Things of the story | they lie among the items, take a place each and can be sold | a page of their own in the menu, KEY: the Bone and Bronze Keys, the Mirror, Amanda, Oil and Fang. They take no place, are never refused, and no shop is offered them; one is kept, and a shop sells no second. An older save's move over on load. The Ruby and the Opal stay items: no script asks for them, they are there to be sold | `Inventory.KEY_ITEMS`, `love/game/native_menu.lua` |
| Better gear | lies down beside the old | takes the old one's place, worn or in the pack, and is put on if that was worn; a second window after "Found ...!" says so, and the old piece pays half its price, or nothing where no shop takes it | `love/game/gear_upgrade.lua` |
| No room in the shop | "Can't carry!" | it says what there is no room for: "No more Keys!" at 99 uses, "Pack is full!" without a free slot | `love/game/full_pack.lua` |
| Weapon change | in the menu | hold the wheel's button, point, let go; the game stands still meanwhile | `love/game/quick_wheel.lua`, `love/render/quick_wheel.lua` |
| Spell change | in the menu | a second wheel; casting has had its own button since the spells were ported | same |

## Which gear replaces which

Only gear that does all the old one does, and more: the same kind by FFA's picture, the same extra effects or more, and for a weapon the
same element with more power, for armour and helmets more power, for a shield all the old one's elements and others. By the ROM's table the
axes go up from Battle to Were to Zeus; the Broad Sword goes for the Blood or the Dragon Sword; Bronze, Iron, Gold, Opal, Dragon and Samurai
armour and helmets go up in power, and the Flame and Ice armour replace those weaker than themselves but nothing replaces them, since
nothing else stops fire or ice. Aegis replaces every shield but the Silver one. Everything else lies down beside the old.

Never replaced: Silver (Gaia's mouth opens only for who wears it, script_027a), the Rusty Sword (it becomes the Excalibur), the Blood Sword
(it heals who strikes with it), the Sickle, the Chain and the Morning Star. The shop of script_0260 that sells a Battle Axe to those without
one takes a better axe for it. `love/game/gear_upgrade_selftest.lua` holds the whole table.

## A minimal status bar

"Can also make a minimal HUD for minimal HUD enjoyers" (the user, 2026-12-25). An option beside FFA's own bar, which stays the default:
small lines in the corner for HP, MP, the will line and money (`love/render/minimal_hud.lua`). Each comes when its number changes and goes
after some seconds; HP stays while a third or less is left, the will line until it is full, and an open menu shows all of them.
`tools/capture_scene.py --hud minimal` shows it.

## The camera leans with the phone

"like gyro aim giving a tiny bit of camera rotation so it looks real 3D" (the user). A controller's gyro and the mouse did this already; now
turning the phone does too, by at most 6 degrees to a side and 4 up or down. "Camera leans" in the options switches all of it, and lets the
phone's gyro rest. A finger on the glass no longer counts as a mouse. Not tried on a real phone.

## Buttons

| action | key | gamepad |
|---|---|---|
| attack | Z | A |
| back | X | B |
| use the item | C | X |
| cast | V | Y |
| Mattock | S | right shoulder |
| weapon wheel | hold A | left shoulder |
| magic wheel | hold D | left trigger |
| menu | M | start |
| options | Escape | back |
| walk | arrows | d-pad or left stick |

`love/app/handy_play_selftest.lua` plays each of these. Scenes `locked-door`, `weapon-wheel` and `magic-wheel` of
`tools/capture_scene.py` show them.

Open: whether the pad's layout feels right on a real pad is for the user to say.
