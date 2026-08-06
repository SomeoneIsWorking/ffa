---
id: I002
kind: instrument
status: trusted
created: 2026-08-06
---

## Instrument

build/ffa --selftest and build/ffa_core_tests — core provisioning + IPS/SHA-1 checks

## Validated by

20 checks incl. 4 published SHA-1 vectors (empty, abc, 56-byte, 1e6 x 'a') and 6 IPS negatives that MUST be rejected (bad magic, truncated data, missing EOF, zero-length RLE, no records). Positive IPS case cross-validated against an independent Python applier: both produce 1451 records / 42594 bytes / sha1 f47e6ca7.

## Known failure modes

(none recorded yet)
