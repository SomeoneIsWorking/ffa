---
id: I040
kind: instrument
status: trusted
created: 2026-09-04
reconfirmed: 2026-09-30
---

## Instrument

`src/app/consumable_item_oracle_main.cpp` (`ffa-consumable-item-oracle`),
`love/oracle/consumable_item.lua`, and `tools/check_consumable_item_oracle.py`.

## Validated by

Live positive (re-run 2026-09-30): four supplied-ROM stat-buff cases execute bank02
`doSpellOrItemEffect`, the shared bank00 timer routines, bank02's 123-byte save writer, and
`clearItemBuff`. They compare every decoded 16-byte item record, all four nibble positions, a `$63`
cap, four Will-scaled durations, the one-active replacement refusal, save-time base stats, and final
restore against `love/game/stat_buff.lua`, `love/game/item_effects.lua` and the durable save
projection: 8/8 cases exact. The same eight-case trace retains I039's three Crystal positives and
adjacent negative control. The comparator rejects an incomplete 7/8 matrix and a changed boosted
stat; the live run mutates one native duration and rejects it.

## Known failure modes

The effect invocation is below the guest `useItemOrSpell` consumption boundary, so guest item
consumption is not compared; the LÖVE runner verifies its own owned consumption order. The guest save
observation captures the four stat bytes when the first 49-byte header block reaches the real byte
writer and counts all 123 payload bytes; it does not claim MBC persistence or reload parity beyond the
mapped save contract. Natural timer expiry and level-up dispatch remain covered by their focused
LÖVE selftests.
