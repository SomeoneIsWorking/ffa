---
id: I033
kind: instrument
status: trusted
created: 2026-08-30
---

## Instrument

tools/check_npc_action_oracle.py + ffa-npc-action-oracle + godot/game/npc_action_oracle_runner.gd

## Validated by

TRUSTED: 2026-09-05 byte-identical guest/native comparison matches 528/528 cases and 37,760/37,760 behavior ticks. It retains 496 cases / 37,008 ticks for speed and high-motion families and adds 32 forward/backward cases / 752 ticks across cardinal/diagonal directions and both tile verdicts. The real spawnNPC argument at createObject supplies physical stride2; the native default is compared against that measurement independently of behavior cadence9. Phase, movement-speed, and backward diagonal object-direction mutations are rejected.

The fixture explicitly clears the source physics-bypass flags and injects only tile collision verdicts. Step cases compare full object direction, aligned-only source tile queries, grid completion, and backward facing restoration. Existing high-motion terminal cases also prove their own source collision-restoration call; ordinary action completion does not substitute for it. The fixture cannot see natural selector/spawn reachability, authored terrain projection, object-to-object collision, applied billboard pose, global scheduling, or whole-frame/cycle timing.

## Known failure modes

(none recorded yet)
