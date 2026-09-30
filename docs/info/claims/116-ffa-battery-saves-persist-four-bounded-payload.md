---
id: C116
kind: claim
status: holds
created: 2026-08-30
tags: love,save,persistence,ffa
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, love/game/save_codec.lua, love/game/session_snapshot.lua, love/game/save_store.lua
---

## Claim

FFA battery saves persist four bounded payload ranges and reconstruct room runtime on load; RNG,
NPC/projectile records, and the Will gauge are transient.

## Evidence

Byte-identical 2026-08-30 rebuild (rom.gb OK, 10,795 symbols). bank02:`7266-7288` writes 49 bytes
`wSRAMSaveHeader d7a7-d7d7`, 50 bytes `wEquippedWeaponPower d6bf-d6f0`, 16 bytes
`wItemInventoryAmount d69b-d6aa`, and the eight-byte map/room/player/form/music/metatile resume
record built by `getGraphicsAndMusicState` at `d4a7-d4ae`, followed by `$c6`.
bank02:`72f2-731e` reads those packed bytes and calls `loadSRAMInitGame`; `7322-7405` derives
spell/equipment/status/XP state and creates a load-room/follower script, while `7a7f-7aec` encodes
the room resume. The excluded addresses are `wRndState0/1 c0b0-c0b1`, `wNpcRuntimeData
c4e0-c59f`, `wProjectileRuntimeData c5c0-c5df`, `wWillCharge d858`, and `wWillChargeSubPoint d880`.
An active stat buff swaps its four unsaved base-stat backup bytes into the save header for the write
and restores the boosted live bytes afterwards.

## What would falsify it

A byte-identical FFA save path writes any excluded transient address into SRAM, or a live save/load
observation restores a poisoned RNG, NPC/projectile runtime, Will charge, or Will subpoint from the
save rather than reconstructing or retaining current runtime state.

## LÖVE status

`love/game/save_codec.lua` and `love/game/session_snapshot.lua` are the durable-schema owners and
`love/save_selftest.lua` covers the envelope round trip. Restored unverified: the native schema's
durable/transient split has not been compared against a live guest save writer in the LÖVE host;
issue 0147 records that rebuild.
