---
id: 145
title: LÖVE NPC actor does not model the guest per-tick NPC runtime
status: open
symptom: The retargeted NPC action oracle cannot compare the LÖVE actor with the byte-identical guest because four pieces of guest runtime state have no LÖVE owner.
tags: love,npc,actions,oracle,re
created: 2026-09-30
updated: 2026-09-30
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
