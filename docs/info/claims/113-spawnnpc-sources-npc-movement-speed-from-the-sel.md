---
id: C113
kind: claim
status: holds
created: 2026-08-30
tags: npc,godot,spawn
depends: godot/game/npc_spawn_state.gd#create, godot/game/npc_spawn_state_self_test.gd#_init, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-08-30
verified_at: 2026-08-30 03:39:41
---

## Claim

spawnNPC sources NPC movement speed from the selected stat row byte +0; NPC_DATA +8 is the metasprite pointer, not speed

## Evidence

The byte-identical disassembly at bank03:$4300-$4309 loads stats row byte zero and stores it to NPC runtime +2, while createObject consumes NPC_DATA +8/+9 as the metasprite pointer. The spawn self-test poisons NPC_DATA +8 with $a5 and proves stats speed 6 wins; the real-ROM Jellyfish/Swampman session proves speeds 9/10.

## What would falsify it

Falsified if a bank03 spawn trace shows runtime +2 written from NPC_DATA +8 or any source other than the selected stats row byte zero.

## Re-confirmed 2026-08-30

Reconfirmed after final integration: the byte-identical disassembly at bank03:$4300-$4309 loads stats row byte zero and stores it to NPC runtime +2, while createObject consumes NPC_DATA +8/+9 as the metasprite pointer. The spawn test poisons NPC_DATA +8 with $a5 and proves stats speed 6 wins; the complete locked Godot verifier and real-ROM Jellyfish/Swampman session prove speeds 9/10.

## Re-confirmed 2026-08-30

2026-08-30 Godot project checker passed npc_spawn_state_self_test and the real-ROM session test: the poison NPC_DATA +8 fixture still selects stats speed 6, and Jellyfish/Swampman retain stat-row speeds 9/10; byte-identical bank03:$4300-$4309 remains the source anchor.
