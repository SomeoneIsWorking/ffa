---
id: I041
kind: instrument
status: trusted
created: 2026-09-04
reconfirmed: 2026-09-30
---

## Instrument

`src/app/npc_status_effect_oracle_main.cpp` (`ffa-npc-status-effect-oracle`),
`love/oracle/npc_status_effect.lua`, and `tools/check_npc_status_effect_oracle.py`.

## Validated by

Live positive (re-run 2026-09-30): four supplied-ROM cases execute bank02 `doSpellOrItemEffect`,
bank00's status-timer setup/replacement/expiry, bank03's complete eight-slot immunity scan, and
bank03 `call_03_418b`. The matrix covers Mute and Sleep through both their spell and item IDs, exact
16-byte source records, empty/partial/full Will inputs, spell mana costs, four vulnerable and four
immune source stat rows, recast replacement, five selected-action classes, and expiry that disables
behavior suppression without clearing stored NPC status bits. All four cases match the LÖVE owners
4/4. The comparator rejects an incomplete 3/4 matrix and a changed immunity result; the live run
mutates Sleep action `$ff` and rejects it.

## Known failure modes

The guest effect invocation is below `useItemOrSpell`, so item consumption is not compared across
runtimes; the LÖVE runner verifies both first-use and recast consumption at its own inventory
boundary. The oracle uses real vulnerable/immune ROM stat rows but installs controlled WRAM
runtime/object records so all eight slots and action classes are deterministic. It does not claim
organic spawn selection, whole-frame scheduling, menu pause timing, or save/load behavior; those
remain covered by production selftests.
