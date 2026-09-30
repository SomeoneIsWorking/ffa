---
id: C115
kind: claim
status: holds
created: 2026-08-30
tags: love,startup,oracle,ffa
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, src/app/new_game_state_oracle_main.cpp, love/game/player_combat.lua, love/game/inventory.lua
---

## Claim

FFA `initStartingStatsAndTimers` produces the canonical deterministic new-game player state: all
sixteen script-flag bytes clear, HP 19/19, MP 6/6, four stats at 2, empty carried inventories, the
equipped Broad Sword / Bronze Helm / Bronze Armor / Bronze Shield, AP/DP 6/6, level 1, XP 0,
next XP 16, money 50, status 0, Will 1.

## Evidence

The byte-identical ROM gate passed, then `src/app/new_game_state_oracle_main.cpp` reproduced the
zero-status boot precondition, invoked bank02:`$6e25` inside SameBoy after poisoning both cleared
WRAM ranges, and compared 84/84 inventory/equipped bytes and every scalar exactly: 84/84 bytes,
AP/DP 6/6, level 1, XP 0, next XP 16, money 50, status 0, Will 1, raw equipped bytes
`01 27 af 11 b0 1c`. A Wisdom mutation was rejected by that comparator.

## What would falsify it

Falsified if the byte-identical gate moves, the live routine produces any different deterministic
byte/scalar, or `initStartingStatsAndTimers` is shown not to delimit the deterministic player-state
fields claimed here.

## LÖVE status

The guest leg survives as a built, CTest-registered producer. The LÖVE side has **no canonical
new-game state owner**: `love/game/player_combat.lua` derives AP/DP/element masks from the decoded
equipment tables but nothing owns the sixteen cleared script flags, empty carried inventories, or
the startup money/XP/level triple. Issue 0146 names the missing owner and the comparator to rebuild
(`tools/check_new_game_state_oracle.py`).
