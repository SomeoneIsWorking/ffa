---
id: C121
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,item,spell,npc,status,timer
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#doSpellOrItemEffect_notBuff, third_party/FFA-Disassembly/src/bank00.asm#useSlep, third_party/FFA-Disassembly/src/bank03_npc.asm#call_03_418b, godot/game/npc_status_effects.gd#apply, godot/game/native_player_effects.gd#cast_equipped_spell
---

## Claim

FFA Mute/Sleep spells $03/$04 and items $13/$14 replace independent global timers of offset-$b + 16 times Will, mark only non-immune NPCs, and suppress exact selected-action classes while active.

## Evidence

After the byte-identical ROM gate, bank02 itemsListMute/itemsListSleep and getWillTimes16PlusB ground the four IDs, shared offset-$b element/duration byte, duration formula, and post-effect Will drain. bank00 useMute/useSlep replace their prior timer; bank03 inflictVulnerableNpcs* filters all eight slots by immunity intersection, while call_03_418b suppresses Mute action $02 and Sleep actions >=$04 only while the matching global timer is active. Focused owner/controller/actor tests and the 88-check real-ROM production session cover six authored targets, pause/expiry, and successful-load reset.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another ID, duration, Will order, immunity rule, recast policy, stored-bit expiry behavior, or selected-action suppression predicate.
