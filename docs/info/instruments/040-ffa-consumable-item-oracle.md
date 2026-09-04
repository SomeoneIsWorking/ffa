---
id: I040
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-consumable-item-oracle + godot/game/consumable_item_oracle_runner.gd + tools/check_consumable_item_oracle.py

## Validated by

After the byte-identical ROM gate, four supplied-ROM stat-buff cases execute bank02
`doSpellOrItemEffect`, the shared bank00 timer routines, bank02's 123-byte save writer, and
`clearItemBuff`. They compare every decoded 16-byte item record, all four nibble positions, a `$63`
cap, four Will-scaled durations, the one-active replacement refusal, save-time base stats, and final
restore with the shipping Godot effect/stat/save owners. The same eight-case trace retains I039's
three Crystal positives and adjacent negative control. The comparator rejects an incomplete 7/8
matrix and a changed boosted stat; every live run mutates one native duration and rejects it.

## Known failure modes

The effect invocation is below the guest `useItemOrSpell` consumption boundary, so guest item
consumption is not compared; the native runner verifies its separately owned consumption order. The
guest save observation captures the four stat bytes when the first 49-byte header block reaches the
real byte writer and counts all 123 payload bytes; it does not claim MBC persistence or reload parity
beyond the already mapped save contract. Natural timer expiry and level-up dispatch remain covered by
their focused shipping-owner tests; this instrument compares the common clear/restore operation they
call.
