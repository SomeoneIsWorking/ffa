---
id: C115
kind: claim
status: holds
created: 2026-08-30
tags: godot,startup,oracle
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#initStartingStatsAndTimers, src/app/new_game_state_oracle_main.cpp, godot/game/new_game_state.gd, tools/check_new_game_state_oracle.py
---

## Claim

FFA initStartingStatsAndTimers produces the canonical deterministic native new-game player state

## Evidence

The byte-identical ROM gate passed, then `tools/check_new_game_state_oracle.py` reproduced the
zero-status boot precondition, invoked bank02:`$6e25` inside SameBoy after poisoning both cleared
WRAM ranges, and compared Godot's production `new_game_state.gd` projection: 84/84
inventory/equipped bytes and every scalar were exact. Observed HP 19/19, MP 6/6, four stats 2,
empty carried inventories, raw equipped bytes 01 27 af 11 b0 1c, AP/DP 6/6, level 1, XP 0,
next XP 16, money 50, status 0, Will 1. A Wisdom mutation was rejected.

## What would falsify it

Falsified if the byte-identical gate moves, the live routine produces any different deterministic byte/scalar, the Godot projection diverges, or initStartingStatsAndTimers is shown not to delimit the deterministic player-state fields claimed here.
