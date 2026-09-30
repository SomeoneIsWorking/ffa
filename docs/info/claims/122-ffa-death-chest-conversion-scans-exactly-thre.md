---
id: C122
kind: claim
status: holds
created: 2026-08-30
tags: love,npc,death,chest,S010,S016
depends: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/death_chest_conversion.lua, love/game/death_chest_position.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA death-chest conversion scans exactly three current spawn types, chooses the first matching slot
or defaults to slot zero, rejects a zero chest-script index, and replaces the dying NPC with chest
actor `0x0c` plus that slot at the nearest tile position.

## Evidence

Byte-identical bank03 `processNpcDeath` at `$483e-$48b4`.

## What would falsify it

A live trace or corrected byte-identical disassembly shows a different spawn-slot scan/default,
zero-script behavior, chest actor mapping, or position transfer.

## Re-confirmed 2026-09-30

`love/game/death_chest_conversion.lua` (`Conversion.resolve`) is the semantic owner and
`love/game/death_chest_selftest.lua` covers matching, duplicate-first, unmatched-default,
zero-script, missed-roll, position and bounded invalid inputs. Instrument I038 retargeted to LÖVE
additionally matches both live selection paths through the actual destroy/spawn transaction, slot
reuse, chest initialization, open-script index, nearest tile and final RNG state.
