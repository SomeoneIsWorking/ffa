---
id: I033
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

tools/check_npc_action_oracle.py + ffa-npc-action-oracle + godot/game/npc_action_oracle_runner.gd

## Validated by

TRUSTED: byte-identical live run produced 480/480 nonzero cases and 36,992/36,992 exact guest/native behavior ticks, split 240/240 allowed/blocked and 120/120 in each direction; comparator rejected an injected phase mutation at the first changed tick. It forces isolated NPC/object records and the collision verdict, so it cannot see organic selector/spawn reachability, natural ROM-metatile-to-authored-floor projection, object-to-object collision, applied billboard pose, RNG/session scheduling, or whole-frame/cycle timing.

## Known failure modes

(none recorded yet)
