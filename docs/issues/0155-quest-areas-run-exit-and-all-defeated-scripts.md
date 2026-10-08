---
id: 155
title: Quest areas never run their exit or all-enemies-defeated scripts
status: open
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
  `$10`; a follower keeps the count from firing. `00:24AA` sets `wRoomClearedStatus` bit 7 first.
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

## Open questions

- Whether the exit script must finish before the next area's entry script starts, or the two can
  overlap; the guest runs exit at scroll start and entry after the scroll.
