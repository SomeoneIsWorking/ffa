---
id: I010
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/reachability.py

## Validated by

--selftest runs three synthetic worlds and asserts the flood can be BOUNDED and BLOCKED, not just that it runs: a fully open room whose neighbours are sealed must stop at one room, a three-room corridor must find exactly three, and an entirely sealed world must find zero. The failure mode ruled out is a flood that reports everything, which would make any comparison against it meaningless — and would have confirmed the wrong conclusion this tool was built to correct. Refuses with exit 2 and 'FLOODED NOTHING' when --rom/--map/--from are missing. Reports TWO bounds rather than one number, because neither reproduces the game's positional half-tile rule and a single figure would be false precision.

## Known failure modes

(none recorded yet)
