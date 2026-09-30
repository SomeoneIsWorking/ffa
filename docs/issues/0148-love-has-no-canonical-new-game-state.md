---
id: 148
title: LÖVE has no canonical FFA new-game state owner
status: open
symptom: No LÖVE owner exists for the sixteen cleared script flags, empty carried inventories, and the startup level/XP/money/Will triple that bank02 initStartingStatsAndTimers writes.
tags: love,startup,new-game,state,oracle
created: 2026-09-30
updated: 2026-09-30
state-items: S010,S017
---

## Root cause

Claim C115 records the guest routine and its 84/84-byte, every-scalar projection. The guest leg
survives as the built, CTest-registered producer `src/app/new_game_state_oracle_main.cpp`. The LÖVE
side has no counterpart: `love/game/player_combat.lua` derives AP/DP and the element masks from the
decoded equipment tables, and `love/selftest.lua` asserts AP 6 / DP 6 / weapon ID 1, but nothing owns
the startup script flags, carried inventory contents, level/XP/next-XP/money, or Will 1, so a save
written from a LÖVE session cannot be compared with a guest new game.

Known failure mode retained from the retired instrument: calling the routine from raw SameBoy reset
RAM without first reproducing boot's zero status is nondeterministic, because `calulateAPDP` runs
first and returns early when the uninitialized Moog bit is set.

## Required resolution

Add a canonical new-game owner that projects the routine's deterministic fields, then restore
`tools/check_new_game_state_oracle.py` retargeted at a `love/oracle/new_game_state.lua` runner.
Acceptance: 84/84 bounded bytes and every scalar exact, with the live set-flag mutation rejected.
