---
id: I046
kind: instrument
status: trusted
created: 2026-09-05
---

## Instrument

`tools/check_npc_damage_recovery_oracle.py`, `ffa-npc-damage-recovery-oracle`, and
`godot/game/npc_damage_recovery_oracle_runner.gd`.

## Validated by

The byte-identical FFA guest and production Godot actor match 1,241/1,241 cases:
144 `processHitNpc` entries and 1,097 `npcRunBehavior` ticks. The guest records 1,093 due
boundaries, 913 recovery calls, and 349 damage calls. Inputs distinguish waiting and zero-wrapped
delay, zero speed, `$2d/$2c` threshold timing, subtraction wrapping/underflow, saved-speed restore,
marked/unmarked/zero/lethal pending damage, exact `$a9` exemption, and source-high/live-low
collision restoration. Entry also compares source X/Y snapping and SFX requests.

The comparator accepts the complete positive matrix and rejects changed native state, missing
cases, unknown fields, and initial values inconsistent with their declared semantic case IDs.
The native runner initializes diagnostic source-shaped state, then calls the same actor
`begin_damage_reaction` and `advance_damage_recovery` methods used by the shipping hit/tick path.

## Known failure modes

Tick samples stop at bank03 `$405e`, after recovery and before action selection/dispatch. NPC
movement, death presentation/rewards, and the complete attack-to-NPC collision chain are outside
this comparison. The entry collision-direction query is injected; the separate production hit
adapter chooses direction after snapping and has its own regression. Synthetic runtime/data
records isolate the mechanism; this is not natural gameplay or whole-session parity.
Presentation/audio sinks and subsequent action handlers are external stubs, not recovery results.
