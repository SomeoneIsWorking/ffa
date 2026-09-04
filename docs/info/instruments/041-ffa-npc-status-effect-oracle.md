---
id: I041
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-npc-status-effect-oracle + godot/game/npc_status_effect_oracle_runner.gd + tools/check_npc_status_effect_oracle.py

## Validated by

After the byte-identical ROM gate, four supplied-ROM cases execute bank02
`doSpellOrItemEffect`, bank00's status-timer setup/replacement/expiry, bank03's complete eight-slot
immunity scan, and bank03 `call_03_418b`. The matrix covers Mute and Sleep through both their spell
and item IDs, exact 16-byte source records, empty/partial/full Will inputs, spell mana costs, four
vulnerable and four immune source stat rows, recast replacement, five selected-action classes, and
expiry that disables behavior suppression without clearing stored NPC status bits. All four cases
match the shipping Godot effect/status owners exactly. The comparator rejects an incomplete 3/4
matrix and a changed immunity result; every live run mutates Sleep action `$ff` and rejects it.

## Known failure modes

The guest effect invocation is below `useItemOrSpell`, so item consumption is not compared across
runtimes; the native runner verifies both first-use and recast consumption at its separately owned
inventory boundary. The oracle uses real vulnerable/immune ROM stat rows but installs controlled
WRAM runtime/object records so all eight slots and action classes are deterministic. It does not
claim organic spawn selection, whole-frame scheduling, menu pause timing, or save/load behavior;
those remain covered by the production session and focused owner tests.
