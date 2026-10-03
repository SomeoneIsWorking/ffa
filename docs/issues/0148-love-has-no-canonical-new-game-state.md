---
id: 148
title: LÖVE has no canonical FFA new-game state owner
status: resolved
symptom: No LÖVE owner exists for the sixteen cleared script flags, empty carried inventories, and the startup level/XP/money/Will triple that bank02 initStartingStatsAndTimers writes.
tags: love,startup,new-game,state,oracle
created: 2026-09-30
updated: 2026-10-04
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

## Resolution (2026-10-04)

`love/game/new_game_state.lua` projects the routine's deterministic fields and returns the live
session owners built from them, so a startup path adopts them instead of restating literals.
`tools/check_new_game_state_oracle.py` exits 0 at **84/84 bounded inventory/equipped bytes, 16/16
script-flag bytes and 16/16 scalars exact** against the retained guest producer, rejecting the live
set-flag mutation, two further live mutations, and its `--selftest`'s malformed-trace cases.

Only one value is a declared literal (the starting Will charge of 1); every other field is decoded
from the ROM or composed from an existing owner. The startup RNG pair is labelled authored policy
and excluded from the denominator, because FFA seeds it from a save register and VBlank.

Carried forward, both outside the producer's bounded reads so the differential cannot see them:

- `wEquippedItem` is written as `$80` by bank02 `$6e5f` while `love/game/inventory.lua` uses
  `Inventory.EMPTY_ID = 0`. Same empty state, different byte; changing the sentinel ripples through
  `equip_item`/`consume_equipped_item`/`validate`.
- `wStatusScreenAPDP`, the level-up temp stats, the script-stack pointer, `initTimers` and
  `wBoyName` are cleared by the routine with no LÖVE owner.

Issue 0112 is **not** closed by this: `love/app.lua` still restates five startup literals because
installing the owner and adding a title-screen New Game/Load selection are separate work.
