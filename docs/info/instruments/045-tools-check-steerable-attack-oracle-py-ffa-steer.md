---
id: I045
kind: instrument
status: trusted
created: 2026-09-05
---

## Instrument

tools/check_steerable_attack_oracle.py + ffa-steerable-attack-oracle + godot/game/steerable_attack_oracle_runner.gd

## Validated by

Byte-identical source normal-entry and attackObjectFunction08 execute 295 cases / 2063 ticks, compared with the shipping Godot attack executor and decoded Ice frame/stream provenance. Covers all 16 held direction nibbles across eight retained headings with both collision verdicts, source entry in four directions, timer hold and zero wrap, changing/released input, and screen-edge/wrap removal. Five changed position/timer/direction/sprite/lifetime samples and a malformed case are rejected by the comparator selftest. Real decoded equipped Ice prelude reaches state8 through FfaNativePlayerAttackRuntime. Scope: active fields plus tile-query counts; collision verdict and NPC-overlap absence are injected. Native inactive slots normalize the original offscreen hardware records to inactive/function0. Sprite upload direction is observed, but actual GPU uploads, rendered Ice sprites, natural world collision, spell-hit transformations, and whole-session timing are outside this instrument.

## Known failure modes

Normal-entry comparison checks post-entry active state under forced allowed collision. The native
normal-record initializer does not yet reproduce its guest tile-collision preflight; only subsequent
state-8 tile-query counts are compared. Do not use this instrument as proof of normal attack-record
collision or whole-spell fidelity.
