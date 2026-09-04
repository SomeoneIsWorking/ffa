---
id: I044
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-music-register-oracle + godot/audio/music_register_oracle_runner.gd + tools/check_music_register_oracle.py

## Validated by

Trusted on the supplied byte-identical ROM: exact 30/30 request matrix, 7,200/7,200 frames, and
11,293 ordered register writes. Its selftest accepts equality and rejects a request-$1c register
mutation plus an incomplete 7,199/7,200 frame matrix.

## Known failure modes

The live comparison is bounded to 240 frames per request. It covers every request and all register
classes but does not prove later finite-loop exits, conditional branches, or late source halt paths;
the decoder validates those edges structurally, not differentially.
