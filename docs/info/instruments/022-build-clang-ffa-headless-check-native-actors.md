---
id: I022
kind: instrument
status: trusted
created: 2026-08-22
---

## Instrument

./build-clang/ffa --headless --check-native-actors

## Validated by

2026-08-22: the first 2936-step run rejected 2 of 5 actors when the native model ignored the one-call PPU presentation latch (player and slot 9 tile order/flip differed); after retaining and explicitly counting the immediately previous semantic call it passed 5/5 with 0 differences. Active attack frame 55 independently passed 3/3. The tool exits nonzero on seeds, missing provenance, or differences and prints every denominator.

## Known failure modes

(none recorded yet)
