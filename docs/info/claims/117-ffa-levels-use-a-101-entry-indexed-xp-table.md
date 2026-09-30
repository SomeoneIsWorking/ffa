---
id: C117
kind: claim
status: holds
created: 2026-08-30
tags: love,progression,level-up,S010,S016
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, love/assets/progression.lua, love/game/level_up.lua, love/game/level_up_window.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA levels use a 101-entry indexed XP table at bank08:`$4dd6` and a confirmed four-row growth choice
that recomputes and fills HP/MP.

## Evidence

Byte-identical disassembly: `checkForLevelUp` at bank00:`$3d4b` compares 24-bit XP >=
`wNextXPLevel` only in main state 0; `setNextXPLevel` indexes bank08:`$4dd6` by `level*3`;
`increaseLevel` at bank02:`$5399` increments/caps level then copies four rows from `$5cfe`; the
selection preview caps Stamina/Power/Wisdom/Will at 99; confirmed commit at `$531c` computes
`min(floor(Stamina^2/10)+19, 999)` HP and `min(floor(Wisdom*94/100)+5, 99)` MP and fills both.

## What would falsify it

A byte-identical build or live guest level-up produces a different threshold index, growth row, level
cap, HP/MP formula, confirmation order, or gauge-fill result for the same starting state.

## Re-confirmed 2026-09-30

`love/assets/progression.lua` decodes all 101 thresholds from the supplied ROM and `love/selftest.lua`
asserts `thresholds[1] == 0`, `thresholds[2] == 16`, `thresholds[101] == 0x0FFFFF` and the four growth
rows. `love/game/level_up.lua` plus `love/game/level_up_window.lua` own the choice, caps and HP/MP
recompute, covered by the LÖVE level-up selftests.

Restored unverified: the bounded 160-event guest lifecycle differential needs the retargeted
`tools/check_level_up_lifecycle_oracle.py`; issue 0148 names the missing `$21` fanfare window and
that oracle.
