---
id: I031
kind: instrument
status: trusted
created: 2026-08-28
---

## Instrument

build-clang/ffa-native-world — deterministic and interactive guest-independent native session/world renderer

## Validated by

Positive real-data runs loaded M0000, rendered 1 room/1,175 triangles and 9 rooms/5,597 triangles with the ROM-decoded FFA player. The other answer was demonstrated by a rejected low max-y spawn, changed and blocked scripted poses, and an interior crossing: the six-frame `--play` run moved `(19.875,2,8.125)` room `(1,1)` to `(20.125,2,8.125)` room `(2,1)`, emitting 9-room streams with 4,209 then 3,493 exact triangles. Unit tests mutate pose pixels and supply blocking/nonblocking synthetic collision; the real-cache acceptance scan finds a traversable interior boundary through production `NativeGameSession`. Structural blind spot: keyboard state itself is not injected in automation, and no synchronized AoM route trace yet establishes collision parity beyond the evidenced primitives.

## Known failure modes

(none recorded yet)
