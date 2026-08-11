---
id: I002
kind: instrument
status: trusted
created: 2026-08-06
---

## Instrument

build/ffa --selftest and build/ffa_core_tests — core provisioning + IPS/SHA-1 checks

## Validated by

20 checks incl. 4 published SHA-1 vectors (empty, abc, 56-byte, 1e6 x 'a') and 6 IPS negatives that MUST be rejected (bad magic, truncated data, missing EOF, zero-length RLE, no records). Positive IPS case: 1451 records / 42594 bytes / sha1 1ef57a4e566ad2339ed0a66389f838752df9c071, confirmed live by `ffa --dx` on the player's own files.

**Correction 2026-08-11.** This section recorded sha1 `f47e6ca7` and called the Python applier an "independent" cross-check. Issue #22 had already retracted both: the `$ff`-padding bug made 768 KiB of the expanded image wrong, and the cross-check was CIRCULAR — the expected value was computed by the same faulty applier. An instrument whose recorded proof is a number the project itself falsified is not validated, it is unexamined. The current value is asserted by `core_tests` and by the shipping `src/core/rom_source.h`, and the two agree.

## Known failure modes

(none recorded yet)
