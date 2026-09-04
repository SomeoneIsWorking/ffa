---
id: C121
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,spell,npc,status,timer
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect_notBuff, third_party/FFA-Disassembly/src/bank00.asm#useSlep, third_party/FFA-Disassembly/src/bank03_npc.asm#call_03_418b, godot/game/npc_status_effects.gd#apply, godot/game/native_player_effects.gd#cast_equipped_spell, src/app/npc_status_effect_oracle_main.cpp#observe_case, godot/game/npc_status_effect_oracle_runner.gd#_run_case, tools/check_npc_status_effect_oracle.py#compare
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:29:00
---

## Claim

FFA Mute/Sleep spells $03/$04 and items $13/$14 replace independent global timers of offset-$b + 16 times Will, mark only non-immune NPCs, and suppress exact selected-action classes while active.

## Evidence

After the byte-identical ROM gate, bank02 itemsListMute/itemsListSleep and getWillTimes16PlusB ground the four IDs, shared offset-$b element/duration byte, duration formula, and post-effect Will drain. bank00 useMute/useSlep replace their prior timer; bank03 inflictVulnerableNpcs* filters all eight slots by immunity intersection, while call_03_418b suppresses Mute action $02 and Sleep actions >=$04 only while the matching global timer is active. Instrument I041 executes all four spell/item routes in the supplied ROM and matches their decoded records, mana/Will changes, four-vulnerable/four-immune status writes, recast timers, action matrices, and retained-bit expiry exactly against the shipping Godot owners. Focused owner/controller/actor tests and the real-ROM production session cover authored targets, pause/expiry, and successful-load reset.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another ID, duration, Will order, immunity rule, recast policy, stored-bit expiry behavior, or selected-action suppression predicate.

## Re-confirmed 2026-09-04

The complete 2026-09-04 repository gate and I041 supplied-ROM four-case Mute/Sleep differential passed after the oracle was wired into the normal verifier.
