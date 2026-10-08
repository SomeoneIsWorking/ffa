---
id: 155
title: Quest areas never run their exit or all-enemies-defeated scripts
status: resolved
symptom: Clearing every enemy in an area spawns no reward chest and leaving an area never restores its music, because the map-$00 table's N+1 and N+2 scripts are decoded but never started.
tags: love,room,story,scripts,S007,S017
created: 2026-10-08
updated: 2026-10-08
state-items: S007, S017
---

## Design

The connected world has no visible rooms. Each guest room is a quest area: entering it spawns its
enemies and runs its entry script, killing all of them runs its all-enemies-defeated script, and
leaving it removes its enemies and runs its exit script, so an uncleared area restarts on return.
A cleared area stays cleared through the script flag its clear script sets (e.g. `wScriptFlags0F.0`
in `script_00d8`), not through any area state of the port's own.

This is the guest's behaviour with the boundary made explicit:

- exit: `roomExitScreenScrollPrep` `01:4B24` calls `runRoomScriptOnRoomExit` `00:2483` (index `N+1`)
  as the scroll begins.
- all defeated: `runRoomScriptIfAllEnemiesDefeated` `03:4C30` calls
  `runRoomScriptOnAllEnemiesDefeated` `00:24A7` (index `N+2`) when `checkAllEnemiesDefeated`
  `03:4BE0` drops `wNumberOfLivingEnemies` to zero, counting collision classes `$90`, `$B0` and
  `$10`. `00:24AA` sets `wRoomClearedStatus` bit 7 first.
- Both start with trigger `C = $C9` and the player direction, like the entry script.

## Map-$00 corpus

| area (x,y) | script | content |
| --- | --- | --- |
| (7,3) | exit `$03E9` | music 25 unless `wScriptFlags0D.7` |
| (6,7) | exit `$0194` | music 20 unless `wScriptFlags0B.0` |
| (9,8) | exit `$00F6` | music 20 unless `wScriptFlags01.3` |
| (9,8) | defeated `$00F7` | music 0 and set `wScriptFlags01.2` once |
| (13,10) | defeated `$00D8` | reward chest (NPC types 89) with `$C9` open script `script_0441` |
| (15,2) | defeated `$042A` | reward chest (NPC types 89) with `$C9` open script `script_0446` |

The exit scripts use only ported opcodes. Both reward chests need `$C9` SetChestOpenScript1
(`$C9-$CB`, unported).

## Resolution

Guest facts, read from the disassembly:

- Exit: `roomExitScreenScrollPrep` `01:4B24` calls `runRoomScriptOnRoomExit` `00:2483` at `01:4B34`
  (table entry `+1`, `C = $C9`, `A` = player direction `& $0F`), after `bossClearStatsObjects` /
  `initEnemiesCounterAndMoveFolower` (boss only) and `playerAttackDestroy` `01:4B31`.
- Census: `checkAllEnemiesDefeated` `03:4BE0` walks the eight `wNpcRuntimeData` records (`$18`
  stride, object id `$FF` = empty) and counts object collision classes (`& $F0`) `$90`, `$B0`, `$10`,
  plus one when `wBossFirstObjectID != $FF`. An unchanged count answers NZ; a new count is stored in
  `wNumberOfLivingEnemies` (`$C5AF`) and answers Z only at zero. The `checkForFollower` call at
  `03:4C26` is unreachable (`cp $01` leaves NZ for a zero count), so a follower does not hold the
  count; followers are class `$D0` and never counted. `initEnemiesCounterAndMoveFolower` `03:4C38`
  primes the count on every room entry (`01:4533`, `01:470F`, `01:474E`) and discards the answer, so
  an empty room never fires.
- `runRoomScriptOnAllEnemiesDefeated` `00:24A7` sets bit 7 of the history head at `00:24AA`, then
  `runScriptByIndex` `00:31AD` returns without starting when `wMainGameStateFlags` bit 1 is set: the
  request is dropped, the area still marked, the zero count already stored.
- History: `wRoomClearedStatus` (`$C400`, 64 map/room byte pairs, most recent first). `clearRoomStatusHistory`
  `00:21B4` fills it with `$FF` from `initMisc` (`00:20BE`, power-on) and script opcode `$AB`
  (`00:0D84`). `loadRoomMetaTilesRLE` `00:242B` clears script flag 7, then
  `getRoomClearedStatusAndUpdateList` `00:21BF` inserts (map, `LoadRoomXY_to_A` `00:220E` room byte) at
  the head and shifts the list down until it displaces the room's own older entry, whose map byte
  becomes the head. Found cleared at old index 0-3 (`B >= $3D`) it answers NZ and `00:2439` sets flag
  7, which the room's setup prefix tests to skip its spawns; found cleared further down, `00:21EF`
  clears the bit and the area respawns. Old index 0-3 is four entries: the area just left plus
  the three before it.

Port:

- `love/game/room_cleared_history.lua` ports `00:21B4`, `00:21BF` and the `00:24AA` bit set;
  `love/game/room_enemy_census.lua` ports `03:4BE0` / `03:4C38` over
  `Lifecycle:runtime_records()`, the live entry or chest in each occupied runtime slot.
- `love/app/room_session.lua` updates the history and flag 7 before the setup prefix evaluates
  (rolled back with the RNG on a refused activation), primes the census, returns the old area's exit
  story instead of activating when the player crosses out, and answers the per-tick census with the
  defeated story or a drop.
- `love/assets/map00_room_scripts.lua` decodes each room's exit and defeated stories;
  `Scripts.runs_story` treats a lone `sEND` as nothing to run.
- `love/app.lua` composes: the exit story runs in the old area's context and the neighbour activates
  on the tick it completes; the census runs every tick and starts the defeated story unless a room
  story or chest script is running. Unported opcodes still refuse by name.

Proven (`love/app/quest_area_selftest.lua`, plus the two owner tests): leaving (6,7) for (6,6) and
(7,3) for (7,4) runs the real exit script (music 20 / 25, none when its gate flag is set) before the
neighbour loads, once per departure; killing the start area (7,5)'s enemies marks it cleared, and
returning from (8,5) sets flag 7 so its setup spawns nothing; (9,8)'s `$00F7` runs once (music 0, flag
10); the drop rule holds at the room session; (13,10) and (15,2) refuse `$C9` by name.

Unreachable for lack of terrain: (9,8), (13,10) and (15,2) have no authored terrain, so their defeated
scripts are proven hosted in (7,5)'s context, not in their own areas. Not ported: the boss term of
`03:4BE0` (no boss owner), the follower move of `03:4C38`, `01:4B2B` and `01:4B31`, opcode `$AB`, and
`$C9` SetChestOpenScript1, which the two reward chests still stop at.

## Decided

- The exit script runs to completion before the next area activates; the guest runs exit at scroll
  start and entry after the scroll, so the two never overlap.
