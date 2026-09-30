---
id: I039
kind: instrument
status: trusted
created: 2026-09-04
reconfirmed: 2026-09-30
---

## Instrument

`src/app/consumable_item_oracle_main.cpp` (`ffa-consumable-item-oracle`),
`love/oracle/consumable_item.lua`, and `tools/check_consumable_item_oracle.py`.

## Validated by

Live positive (re-run 2026-09-30): the generalized consumable oracle's three Crystal cases and one
non-Crystal control compare the supplied ROM's exact 16-byte item record and live bank02 dispatch
with the LÖVE effect controller 4/4. Crystal fills empty, partial, and already-full charge to `$40`
while preserving subpoints 0, 23, and 255; the control is rejected and preserves state. The
comparator selftest accepts the exact matrix and rejects a changed Crystal charge and an incomplete
7/8 matrix; the live run resets the partial subpoint to zero and rejects it.

## Known failure modes

The comparison bounds the guest at `doSpellOrItemEffect` and the LÖVE side at
`love/game/player_effects.lua`'s equipped-item route. It proves the shared decoded-record, route,
charge, and subpoint contract; it does not claim that guest and native inventory-consumption
schedules are the same.
