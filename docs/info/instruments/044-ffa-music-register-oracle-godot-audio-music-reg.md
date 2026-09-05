---
id: I044
kind: instrument
status: trusted
created: 2026-09-04
---

## Instrument

ffa-music-register-oracle + godot/audio/music_register_oracle_runner.gd + tools/check_music_register_oracle.py

## Validated by

Trusted on the supplied byte-identical ROM: exact 30/30 request matrix, 649,606 guest frames,
1,042,955 ordered register writes, and matching lifecycle classes (5 finished, 8 repeated-state
loops, and 17 active at the 30,000-frame observation bound; no selected request reached the source
halt opcode). Repeated-state traces compare through the longer side by projecting only the proven
cycle period. Its selftest accepts equality and rejects register and lifecycle mutations plus a
missing lifecycle record.

## Known failure modes

The live comparison observes every request through a 30,000-frame per-request bound or until a
finite end, source halt, or repeated complete sequencer state. Requests reported active are not
claimed to have a proven cycle beyond that bound; source halt remains structurally decoded but was
not selected by requests 1..30 in this ROM.
