---
id: I035
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

ffa-player-shield-contact-oracle + tools/check_player_shield_contact_oracle.py

## Validated by

C++ selftest distinguishes four directions and two outcomes; Python selftest accepts the exact 8-case matrix while rejecting a changed position and a 7/8 denominator; live guest/native comparison rejects a changed collision class.

## Known failure modes

The guest fixture forces the real `pushObject` boundary verdict and stubs its tile/NPC collision
queries to isolate both outcomes. It proves the reaction transition and real speed-scaled movement,
not that organic guest collision geometry corresponds to the authored Godot floor at every position.
