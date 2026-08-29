---
id: 107
title: Native NPC spawn read movement speed from the metasprite pointer
status: resolved
symptom: NPC movement speed changed with NPC_DATA byte +8, producing Jellyfish/Swampman speeds $72/$96 instead of stat-row speeds $09/$0a
tags: godot,npc,spawn,behavior,ffa
created: 2026-08-30
updated: 2026-08-30
state-items: S016
---

Root cause: `npc_spawn_state.gd` treated NPC_DATA `+8` as speed, but bank03 `spawnNPC`
copies selected NPC stats byte `+0` to runtime `+2`; NPC_DATA `+8/+9` is the metasprite pointer
passed to `createObject`.

Resolution: spawn state now reads stats `+0`. The focused test poisons NPC_DATA `+8` with `$a5`
and proves stats speed 6 wins, while the real-ROM session proves Jellyfish/Swampman speeds 9/10.
Claim C113 records the source evidence and falsifier.
