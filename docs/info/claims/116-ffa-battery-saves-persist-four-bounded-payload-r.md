---
id: C116
kind: claim
status: holds
created: 2026-08-30
tags:
reconfirmed: 2026-09-04
verified_at: 2026-09-04 19:01:14
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#jp_02_71fb, godot/game/native_session_snapshot.gd#capture, godot/game/native_save_controller.gd#_load, godot/audio/native_audio.gd#snapshot, godot/app/native_game_session.gd#native_snapshot, src/app/consumable_item_oracle_main.cpp#observe_buff_case, tools/check_consumable_item_oracle.py#compare
---

## Claim

FFA battery saves persist four bounded payload ranges and reconstruct room runtime on load; RNG, NPC/projectile records, and the Will gauge are transient

## Evidence

Byte-identical 2026-08-30 rebuild (rom.gb OK, 10,795 symbols). bank02:7266-7288 writes 49 bytes wSRAMSaveHeader d7a7-d7d7, 50 bytes wEquippedWeaponPower d6bf-d6f0, 16 bytes wItemInventoryAmount d69b-d6aa, and the eight-byte map/room/player/form/music/metatile resume record built by getGraphicsAndMusicState at d4a7-d4ae, followed by c6. bank02:72f2-731e reads those packed bytes and calls loadSRAMInitGame; 7322-7405 derives spell/equipment/status/XP state and creates a load-room/follower script, while 7a7f-7aec encodes the room resume. The excluded addresses are wRndState0/1 c0b0-c0b1, wNpcRuntimeData c4e0-c59f, wProjectileRuntimeData c5c0-c5df, wWillCharge d858, and wWillChargeSubPoint d880. Instrument I040 additionally observes all 123 payload bytes passing through the live writer while a stat buff is active: the guest swaps the four base-stat backup bytes into the save header and restores the boosted live bytes afterward. Native saves now project those same base stats without mutating the live buff, while the separate refused-load rollback snapshot retains the boosted live state.

Native schema v5 also projects the source resume record's `wMusic` through the semantic
`sSET_MUSIC`/audio boundary. Because native status flags are durable adapted state, it additionally
retains an active temporary status request so a load cannot restore a transformed player with the
wrong soundtrack.

## What would falsify it

A byte-identical FFA save path writes any excluded transient address into SRAM, or a live save/load observation restores a poisoned RNG, NPC/projectile runtime, Will charge, or Will subpoint from the save rather than reconstructing or retaining current runtime state.

## Re-confirmed 2026-09-04

The complete 2026-09-04 repository gate and I040 live supplied-ROM save observation passed after native durable/live snapshot separation.

## Re-confirmed 2026-09-04

Schema-v5 production music session round-trip passed persistent request 7 plus active temporary
request `$12`, and the complete 2026-09-04 landing gate passed.
