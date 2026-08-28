---
id: I031
kind: instrument
status: trusted
created: 2026-08-28
---

## Instrument

build-clang/ffa-native-world — deterministic guest-independent native session/world renderer

## Validated by

Positive real-data runs loaded M0000, rendered 1 room/1,175 triangles and 9 rooms/5,597 triangles with the ROM-decoded FFA player. The other answer was demonstrated three ways: max-y 4 rejected the same spawn that max-y 6 grounded at y=5; 8 right ticks changed the FFA pose/view; 64 requested right ticks stopped at x=78.9375 against the authored x=79 wall. Unit tests mutate pose pixels and supply blocking/nonblocking synthetic collision. Structural blind spot: it proves deterministic scripted movement/rendering, not interactive input, a room-boundary crossing, or AoM runtime parity.

## Known failure modes

(none recorded yet)
