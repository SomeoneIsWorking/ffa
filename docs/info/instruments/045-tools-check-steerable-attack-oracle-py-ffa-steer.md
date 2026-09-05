---
id: I045
kind: instrument
status: trusted
created: 2026-09-05
---

## Instrument

tools/check_steerable_attack_oracle.py + ffa-steerable-attack-oracle + godot/game/steerable_attack_oracle_runner.gd

## Validated by

Byte-identical source normal-entry and attackObjectFunction08 execute 335 cases / 2343 ticks, compared with the shipping Godot attack executor and decoded Ice frame/stream provenance. Covers all 16 held direction nibbles across eight retained headings with both collision verdicts, source entry in four directions, timer hold and zero wrap, changing/released input, and screen-edge/wrap removal. Entry includes both collision verdicts at five player byte positions in all four streams: 315 accepted entries, 20 retired entries, and 335 entry tile queries. Six changed position/timer/direction/sprite/collision-count/lifetime samples and a malformed case are rejected by the comparator selftest. Real decoded equipped Ice prelude reaches state8 through FfaNativePlayerAttackRuntime. Scope: active fields plus tile-query counts at entry and subsequent state-8 ticks; collision verdict and NPC-overlap absence are injected. Native inactive slots normalize the original offscreen hardware records to inactive/function0. Sprite upload direction is observed, but actual GPU uploads, rendered Ice sprites, natural world collision, spell-hit transformations, and whole-session timing are outside this instrument.

## Known failure modes

Entry comparison executes bank01:$5538-$5597 through the guest's real moveGridlessObject;
the injected tile verdict does not exercise attackTile effects or NPC-hit mutation. It establishes
normal-record collision retirement and byte-wrapped placement for the Ice entry, not all attack
programs, state-7 target-relative collision, or whole-spell fidelity.
