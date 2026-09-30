---
id: C113
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,spawn,ffa
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_spawn_state.lua, love/assets/npc_roster.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

`spawnNPC` sources NPC movement speed from the selected stat row byte +0; NPC_DATA +8 is the
metasprite pointer, not speed.

## Evidence

The byte-identical disassembly at bank03:`$4300-$4309` loads stats row byte zero and stores it to
NPC runtime +2, while `createObject` consumes NPC_DATA +8/+9 as the metasprite pointer.

## What would falsify it

Falsified if a bank03 spawn trace shows runtime +2 written from NPC_DATA +8 or any source other
than the selected stats row byte zero.

## Re-confirmed 2026-09-30

`love/game/npc_spawn_state.lua` (`SpawnState.create`) reads the selected stats row and the LÖVE
selftest suite proves the poison fixture: NPC_DATA +8 is poisoned while the stat-row speed wins.
`love/selftest.lua` also decodes real ROM actors and asserts `rabite_stats.speed == 6` and
`physical_defense == 1` from the stat table itself, and issue 0145's sibling checks keep the real
Jellyfish/Swampman stat speeds reachable through `love/game/room_npc_roster.lua`.
