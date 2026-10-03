---
id: 145
title: LÖVE NPC actor does not model the guest per-tick NPC runtime
status: resolved
symptom: The retargeted NPC action oracle cannot compare the LÖVE actor with the byte-identical guest because four pieces of guest runtime state have no LÖVE owner.
tags: love,npc,actions,oracle,re
created: 2026-09-30
updated: 2026-10-04
state-items: S010,S017
---

## Root cause

`tools/check_npc_action_oracle.py` compared 528 forced action/direction/verdict cases and 37,760
behavior ticks between the guest `npcRunBehavior` and the native actor. Its native leg was the
retired Godot tree, so the comparator was deleted. The LÖVE native leg is ported
(`love/oracle/npc_action.lua`, 422 lines, fails loudly rather than inventing values) and refuses on
the first sample:

1. `wNpcRuntimeData+6` has no owner. `love/game/npc_collision_adapter.lua`'s `preflight` returns
   `allowed/collision_mode/nearest_8px/probe_8px/room_origin/metatile_positions/reason` and no
   runtime direction byte; `love/game/npc_actor.lua` holds none. The guest writes
   `$81/$42/$14/$28` and the lateral-sign variants `$41/$82/$24/$18` in 36,752 of 75,520 compared
   states, so it is load-bearing.
2. `object_direction` has a producer but no owner: `love/game/npc_motion.lua` emits
   `object_direction_byte` and `preserve_object_direction`, but `NpcActor:tick` stores neither.
3. The per-tick behavior-delay gate is missing. `npcRunBehavior` runs no action unless
   `behavior_delay == 1` and otherwise decrements; `NpcActor:tick` consults the delay only when
   `current_action < 0` and never writes back `result.behavior_delay`, so every multi-tick case
   desynchronizes (guest `1->9`, LÖVE `1->1`).
4. Diagonal step directions cannot run: `NpcActor:refresh_pose` accepts only cardinal masks, so
   8 of 528 cases abort at tick 0.

Measured: 272 of 528 cases produce a different tick count and 8 produce none. Claims C110, C111,
C112 and C114 (the last is now falsified for this host) depend on these owners.

## Required resolution

Port the four gaps in `love/game/npc_collision_adapter.lua` and `love/game/npc_actor.lua`, then
restore `tools/check_npc_action_oracle.py` retargeted at `love/oracle/npc_action.lua` (producer
`love-native-actor`) and register its `--selftest` in `CMakeLists.txt`. Acceptance: the comparator
exits 0 with 528/528 cases and 37,760/37,760 ticks exact and its injected mutation rejected.

## What was tried / dead ends

Reading the retired Godot adapter to copy its values was rejected: the direction byte, the object
direction and the delay gate are guest rules, and copying a constant table instead of porting the
transition is exactly the fake-mechanism failure this project forbids.

## Resolution (2026-10-04)

All four owners landed and the differential is restored. `tools/check_npc_action_oracle.py`
exits 0 at **528/528 cases and 37,760/37,760 behavior ticks exact** (allowed 264/264, blocked
264/264), rejecting five injected mutations and six malformed traces; the guest producer's own
`--selftest` is unchanged and `scripts/build-rom.sh` still prints `byte-identical`.

Two real defects surfaced while closing it and were fixed at their root:

- **`love/game/npc_collision_adapter.lua`'s `PREFLIGHT_DELTAS` was the transpose of bank01
  `data_01_772f`.** `call_01_7639` loads D first and `$54be-$54fc` use D as the *x* component, so
  the table read `(x = E, z = D)`. All 32 entries are now byte-for-byte against the disassembly.
- **`love/game/npc_cadenced_motion.lua`'s delay index was wrong even with the right table.** The
  index is `base(phase) + (counter & 1)` with the base from `dec C / sla C` saturating at `$42`,
  added to the window base at `$5345`; the parity is the *pre*-increment counter's bit 0 while
  `$5325` gates the speed reset on the *post*-increment value, and the phase carries forward
  through `call_03_5369`. Reading the phase at each level ran extra phases and lost 7,310 ticks.

`love/game/npc_motion.lua` also gained the two gates its own disassembly requires: `vector()`
decomposes through `axis()` so a diagonal mask steps along the lower axis, and the authored
occupancy gate is consulted only from an 8-pixel-aligned source per bank00 `$0749-$0752` — before,
an unaligned step was blocked by authored geometry the guest walks straight through.

Carried forward: the adapter's `collision_mode` 0/6/7 early-outs still stand in for
`checkObjectTileCollisions` internals the guest producer stubs wholesale, and no corpus case
carries a mode-0 flag.
