---
id: I038
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-npc-death-reward-oracle + godot/game/npc_death_reward_oracle_runner.gd + tools/check_npc_death_reward_oracle.py

## Validated by

Live positive: after the byte-identical ROM gate, four Chibidevil processNpcDeath cases match the production Godot roster exactly across reward RNG/arithmetic, XP and money saturation, miss, matching-slot and unmatched-slot-zero chest selection, source object/runtime-slot replacement, two spawn RNG draws, chest collision/HP initialization, open-script slot, nearest tile, and final RNG state. The comparator selftest rejects a changed reward RNG byte and incomplete 3/4 matrix; every live run mutates the matched chest actor and rejects it.

## Known failure modes

The oracle bounds `processNpcDeath` through the immediate dynamic-chest spawn. It does not compare
hit entry or the preceding recovery duration: the native fixture enters the production reaction,
then seeds its expiry so HP application and restored collision flags feed the death boundary.
The separate I046 recovery oracle covers that timing. This oracle also does not compare
the later player collision, chest-program messages/effects, or empty-chest conversion against a
live guest; those paths retain production-session regressions. Other actors and collision classes
remain covered by focused source-grounded tests rather than this four-case Chibidevil matrix.
