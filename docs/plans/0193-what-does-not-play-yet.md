---
id: 193
title: What does not play yet
status: in-progress
created: 2026-12-23
state_items: S005, S010, S015
---

# 0193: What does not play yet

Goal: the logic the LÖVE product refuses today is ported, in the order the story first needs it, so that the game plays from the opening to the
ending once every room is built (plan 0192). The list comes from the tables in the ROM, not from play: `tools/check_room_script_opcodes.py` walks
all 1,354 script entries, and the NPC census in the selftest walks all 191 NPC types.

At the start, 202 of the 256 script opcodes run, and 180 of 1,561 script programs stop at one that does not. No NPC type selects one of the 34
NPC action rows that refuse by name (`call_03_4ef0`, `npcDeathAction` and the undefined rows), so those need no work.

## The list, by where the story first needs it

| # | what | first needed | guest code | state |
|---|---|---|---|---|
| 1 | Touching an enemy hurts: damage, knockback, blinking, no second hit meanwhile | opening arena | `playerCollisionHandling` 01:4F7B, `playerHit` 01:50AC, `playerDamagedEffect` 01:4B38 | runs |
| 2 | Death: at 0 HP script_0007, then a reset | opening arena | `checkForPlayerDeath` 00:3E46 | runs |
| 3 | Bosses, 21 of them, with their projectiles and their defeat scripts (`$FE`) | Jackal, script_00e6 | bank 04 4090-4738, `bossDataTable` 04:4739 | runs; `tools/check_boss_oracle.py` agrees with the guest on all 21 |
| 4 | The opening itself: New Game runs script_0003, with name entry (`$C6`) | the first minute | `titleScreenIntroScrollEnd` 02:7CD8 | runs where the arena of map $01 is built |
| 5 | Player poses and speed in scripts (`$84`-`$8B`, `$A3`-`$A6`), set position (`$x9`), `$DE`, `$DC`/`$DD` text lock | script_0531, 0536 | 00:0153-01F3, 00:123E, 00:15FB | runs |
| 6 | Scripted room scrolls (`$E8`-`$EB`) and `$EF` next-room override | the fall, script_0535/0536 | 00:0F5A, 00:0E7F | runs |
| 7 | A companion: `$9C`, follower object, its attacks and its Ask script | the girl, then Bogard | `giveFollower` 00:0F0A, `checkForFollower` 00:28C2 | runs |
| 8 | Chests with scripts: `$C9`-`$CB`, `$AF` | first caves | 00:390E, 00:2CE7 | runs |
| 9 | Spike damage | first caves | issue 0172 | runs |
| 10 | Weapon frames other than the sword's, chain pull, attack-tile scripts | Chain Flail, Mattock | `weaponAnimations` 01:5DCD, 01:5214, 01:5203 | runs; pushing a snowman or an empty chest with it |
| 11 | `$EC` into a room that still has live NPCs | various | `love/app/room_session.lua` | runs |
| 12 | `$ED`/`$EE` run the exit or all-killed script | script_01a0 | 00:0E77, 00:0E7B | runs |
| 13 | Chocobo, Chocobot, Chocoboat, minecart | Chocobo's egg | 01:5136-5195, 00:01A3-01DB | runs: the boat swims FFA's water at the stage's height (`love/world/water.lua`), and the shores turn it into the Chocobot and back; sliding is row 15; a save keeps the minecart ride, as form 4 of 00:0191 and 02:73F7 do |
| 14 | The map screen (`$A9`, `$AC`-`$AE`) | any overworld room | 00:0D5F-1204 | runs: the menu's Map (`love/app/map_overview.lua`, `love/assets/overview.lua`), checked by `love/app/map_overview_selftest.lua` |
| 15 | Will-charged special attacks, Lights items, ice | optional, later | `love/game/active_attack.lua` | attacks run; carrying floors take the player and NPCs along (`love/game/object_slide.lua`, `npc_slide.lua`), and a step once begun runs to the 8px grid (00:06AD); Lights items lift a script's darkness (`love/game/player_status.lua`) |
| 16 | Screen effects: letterbox, dark, fade to white (`$B6`-`$B9`, `$BE`) | the falls, the ending | 00:0D8C, 00:1178, 00:10A7 | runs |
| 17 | The ending: script_019f into 053f-0541, `$FF`, `$C8` | the last room | 00:3A9B | runs to The End in 21,868 ticks (`love/app/ending_selftest.lua`); the last picture and the black room between scenes are shown flat (`love/app/picture_room.lua`) |
| 18 | The save's gaps: follower, form, metatiles | first save | issue 0178, 02:73E4 | runs: `love/app/save_resume.lua` runs back what loadSRAMCreateInitScript 02:7A7F writes, with the names and the song; saves from before still load |
| 19 | Scenes in places the 3D rooms have no floor: a player on rock or over a lake, a thing behind a north door (row $FF), a tower falling in its wall; the message control `$1F` | script_00ef, 0249 | 01:44A5, 00:35DD | runs |
| 20 | A level-up held the game for good unless a button fell in a window of two ticks; the guest waits (02:682A, 02:51DA) | the first level-up | `love/game/menu_dispatch_latency.lua` | runs; `tools/check_level_up_lifecycle_oracle.py` still agrees on 159 of 159 events |
| 21 | The place's song after a level-up's fanfare or an ailment's music | the first level-up | 00:11A8-11B6, 02:4EF7, 02:79D2 | runs (`love/app/jingle_selftest.lua`) |
| 22 | Leaping enemies moved by wrong tables: 27 of the profiles for actions `$24`-`$3F` were copied one block off, one height profile had four steps too many, and a leap asked for ground on every step instead of once before it starts | the first leaping enemy | `data_01_776f` 01:776F, `data_01_7941` 01:7941, `call_03_5499` 03:5499 | runs; the selftest compares every step of every profile with the ROM, and `tools/check_npc_action_oracle.py` agrees with the guest on all 1,230 cases |
| 23 | A jump is drawn as height, and a script's jump of the player crosses what lies between: Marcie's throw over the gap of 0F(1,4) lands where FFA's does | script_0249 | 00:0D1B, 00:0919, 00:31A5 | runs (`love/app/player_jump.lua`) |
| 24 | Putting on a weapon lost the worn one for good; the menu showed items as numbers and more rows than fit | the second weapon | 02:4DC1-4DF4 | runs: the two trade places, the menu names things, shows what is worn and scrolls |
| 25 | Slep and Mute could not be cast while an enemy lived, and would have held nobody | the first Slep | `getNpcElementalImmunities` 03:4AE3, `call_03_418b` 03:418B | runs |

`tools/play_room_scripts.lua MAP clear|set` plays every script of every built room to its end. It starts an entry story without the room's own
spawns, so 03(0,1), 04(6,2) and 0F(1,5) stop there; walked into, all three play through.

## What stays as it is

- A snowman or an empty chest pushed onto a floor switch is not tried on a real switch, and nothing stops it against another object.
- The ROM's table holds 27 leftover item and equipment names in Japanese, which decode to nonsense. Nobody sees them: no script gives one
  (`sGIVE_ITEM`, `sGIVE_EQUIPMENT`) and none of the seventeen shops sells one.
- Actions `call_03_4ef0`, `npcDeathAction` and the undefined rows refuse by name; no NPC type picks them.

## Opcodes that stop a script

First stops: `$AF` 53, `$FE` 34, `$C9` 20, `$84` 12, `$86` 12, `$8A` 9, `$87` 8, `$9C` 7, `$85` 5, `$DE` 5, `$DC` 4, `$88` 2, `$99` 2, `$EF` 2, and
one each for `$19`, `$81`, `$A2`, `$C6`, `$CA`. A script stops once, so others hide behind these.

## Bosses by room script

Jackal 00e6, Vampire 01a6, Hydra 01a0, Megapede 01a9, Medusa 01ac, Davias 01af, Cyclops 01b2, Garuda 01b5, Golem 01b8, Chimera 01c4, Kary 01be,
Iflyte 01c1, Kraken 01c7, Lich 01ca, the three dragons 01a3, Julius 011e and 019d. The Dark Lord (01bb) is an ordinary NPC fight.
