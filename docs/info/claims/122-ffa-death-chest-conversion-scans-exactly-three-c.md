---
id: C122
kind: claim
status: holds
created: 2026-08-30
tags: godot,npc,death,chest,S010,S016
depends: godot/game/death_chest_conversion.gd#resolve, godot/game/death_chest_conversion_self_test.gd#_init, src/app/npc_death_reward_oracle_main.cpp#observe_case, godot/game/npc_death_reward_oracle_runner.gd#_run_case, tools/check_npc_death_reward_oracle.py#compare
reconfirmed: 2026-09-04
verified_at: 2026-09-04 14:56:08
---

## Claim

FFA death-chest conversion scans exactly three current spawn types, chooses the first matching slot or defaults to slot zero, rejects a zero chest-script index, and replaces the dying NPC with chest actor 0x0c plus that slot at the nearest tile position

## Evidence

Byte-identical bank03 `processNpcDeath` at `$483e-$48b4`;
`death_chest_conversion_self_test` exercises matching, duplicate-first, unmatched-default,
zero-script, missed-roll, position, and bounded invalid inputs (9 checks). Instrument I038's live
four-case differential verifies the second-slot match and unmatched slot-zero fallback through the
guest's actual destroy/spawn path and the shipping Godot roster, including reused object/runtime
slots, selected chest collision/HP initialization, script slot, nearest tile, and final RNG state.

## What would falsify it

A live trace or corrected byte-identical disassembly shows a different spawn-slot scan/default, zero-script behavior, chest actor mapping, or position transfer.

## Re-confirmed 2026-09-04

Instrument I038: live guest and shipping Godot match second-slot and unmatched slot-zero conversion through actual destroy/spawn, including object/runtime-slot reuse, chest initialization, selected open-script index, nearest tile, and final RNG state.
