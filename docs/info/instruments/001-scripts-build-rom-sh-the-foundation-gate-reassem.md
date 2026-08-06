---
id: I001
kind: instrument
status: trusted
created: 2026-08-06
---

## Instrument

scripts/build-rom.sh — the foundation gate: reassembles the disassembly and compares byte-for-byte against the player's ROM

## Validated by

Run against both classes on 2026-08-06: exit 0 + 'byte-identical' on the real ROM; exit 1 + 'rebuilt ROM differs' on a random 256 KiB file. The no-ROM path prints an explicit 'gate 2 SKIPPED' warning naming what was NOT checked, so a partial run cannot read as a pass.

## Known failure modes

(none recorded yet)
