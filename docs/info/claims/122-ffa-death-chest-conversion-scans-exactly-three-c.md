---
id: C122
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,death,chest,S010,S016
depends: godot/game/death_chest_conversion.gd#resolve, godot/game/death_chest_conversion_self_test.gd#_init
---

## Claim

FFA death-chest conversion scans exactly three current spawn types, chooses the first matching slot or defaults to slot zero, rejects a zero chest-script index, and replaces the dying NPC with chest actor 0x0c plus that slot at the nearest tile position

## Evidence

Byte-identical bank03 `processNpcDeath` at `$483e-$48b4`;
`death_chest_conversion_self_test` exercises matching, duplicate-first, unmatched-default,
zero-script, missed-roll, position, and bounded invalid inputs (9 checks).

## What would falsify it

A live trace or corrected byte-identical disassembly shows a different spawn-slot scan/default, zero-script behavior, chest actor mapping, or position transfer.
