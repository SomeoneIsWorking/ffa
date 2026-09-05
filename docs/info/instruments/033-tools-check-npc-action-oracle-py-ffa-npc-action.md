---
id: I033
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

tools/check_npc_action_oracle.py + ffa-npc-action-oracle + godot/game/npc_action_oracle_runner.gd

## Validated by

TRUSTED: 2026-09-05 byte-identical live run produced 496/496 nonzero cases and 37,008/37,008 exact guest/native behavior ticks, split 248/248 allowed/blocked and 124/124 in each direction. The matrix includes speed actions `$0e/$0f` and the existing high-motion families. Before the speed fix, the comparator reported `0f.east.allowed tick 0 after.movement_speed: guest=9 native=246`; the fixture poisons mutable speed independently of the decoded stat speed. Phase and movement-speed mutations must both be rejected. It forces isolated NPC/object records and the collision verdict, so it cannot see organic selector/spawn reachability, natural ROM-metatile-to-authored-floor projection, object-to-object collision, applied billboard pose, RNG/session scheduling, or whole-frame/cycle timing. Speed actions require zero collision preflights; high-motion cases require one initial preflight.

## Known failure modes

(none recorded yet)
