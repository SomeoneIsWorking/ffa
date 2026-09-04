---
id: C117
kind: claim
status: holds
created: 2026-08-30
tags: godot,progression,level-up,S010,S016
depends: godot/assets/ffa_progression_decoder.gd#decode, godot/game/level_up_state.gd#handle_input, godot/app/native_game_session.gd#_fixed_tick
reconfirmed: 2026-09-04
verified_at: 2026-09-04 12:44:41
---

## Claim

FFA levels use a 101-entry indexed XP table and a confirmed four-row growth choice that recomputes and fills HP/MP

## Evidence

Byte-identical disassembly: checkForLevelUp at bank00:$3d4b compares 24-bit XP >= wNextXPLevel only in main state 0; setNextXPLevel indexes bank08:$4dd6 by level*3; increaseLevel at bank02:$5399 increments/caps level then copies four rows from $5cfe; the selection preview caps Stamina/Power/Wisdom/Will at 99; confirmed commit at $531c computes min(floor(Stamina^2/10)+19,999) HP and min(floor(Wisdom*94/100)+5,99) MP and fills both. The supplied-ROM decoder covers 101/101 thresholds and 4/4 rows with terminal/row mutations rejected; the production session crosses XP 16, pauses, commits Power, reaches level 2/next XP 44/stats 3,4,2,3/AP 8/DP 7, and fills HP/MP.

## What would falsify it

A byte-identical build or live guest level-up produces a different threshold index, growth row, level cap, HP/MP formula, confirmation order, or gauge-fill result for the same starting state.

## Re-confirmed 2026-08-30

Reconfirmed after implementation completion: supplied-ROM decoder 7/7, level-up owner 13/13, player-effect boundary 6/6, production session 74 checks, default launcher render, and complete scripts/verify.py gate all pass; byte-identical disassembly gate reports 10,795 symbols.

## Re-confirmed 2026-09-04

2026-09-04: `scripts/build-rom.sh` rebuilt a byte-identical ROM; `scripts/verify.py` passed the FFA
progression decoder self-test, the 42-check level-up state test, all 187 fullscreen level-up
sequence checks, three dedicated real-ROM production level-up checks, 118 general real-ROM session
checks, and the complete 82-script Godot, 52-CTest, 57-translation-unit landing gate after
`windowInitContents`/`windowPrintMenuText` content cadence was composed.
