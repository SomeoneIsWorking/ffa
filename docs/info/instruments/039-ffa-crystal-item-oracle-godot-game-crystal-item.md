---
id: I039
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-consumable-item-oracle + godot/game/consumable_item_oracle_runner.gd + tools/check_consumable_item_oracle.py

## Validated by

Live positive: after the byte-identical ROM gate, the generalized consumable oracle's three Crystal cases and one non-Crystal control compare the supplied ROM's exact item record and live bank02 dispatch with the shipping Godot effect controller. Crystal fills empty, partial, and already-full charge to `$40` while preserving subpoints 0, 23, and 255; the control is rejected and preserves state. The comparator selftest rejects a changed Crystal charge and incomplete matrix, and every live run resets the partial subpoint to zero and rejects it.

## Known failure modes

The comparison bounds the guest at `doSpellOrItemEffect` and the native side at
`FfaNativePlayerEffects.use_equipped_item`. It proves the shared decoded-record, route, charge, and
subpoint contract; it does not claim that the guest and native inventory-consumption schedules are
the same. The guest HUD draw calls are counted with return stubs so the effect cannot block on PPU
state, while the already source-tile-verified native HUD remains outside this state comparison.
