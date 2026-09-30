---
id: C121
kind: claim
status: holds
created: 2026-08-30
tags: love,item,spell,npc,status,timer,ffa
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_status_effects.lua, love/game/player_effects.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA Mute/Sleep spells `$03/$04` and items `$13/$14` replace independent global timers of
offset-`$b + 16` times Will, mark only non-immune NPCs, and suppress exact selected-action classes
while active.

## Evidence

After the byte-identical ROM gate, bank02 `itemsListMute`/`itemsListSleep` and
`getWillTimes16PlusB` ground the four IDs, the shared offset-`$b` element/duration byte, the duration
formula, and the post-effect Will drain. bank00 `useMute`/`useSlep` replace their prior timer;
bank03 `inflictVulnerableNpcs*` filters all eight slots by immunity intersection, while
`call_03_418b` suppresses Mute action `$02` and Sleep actions `>=$04` only while the matching global
timer is active.

## What would falsify it

A byte-identical disassembly change or live guest trace shows another ID, duration, Will order,
immunity rule, recast policy, stored-bit expiry behavior, or selected-action suppression predicate.

## Re-confirmed 2026-09-30

Instrument I041 retargeted to the LÖVE host: `love/oracle/npc_status_effect.lua` drives
`love/game/npc_status_effects.lua` through `love/game/player_effects.lua`, `love/game/inventory.lua`,
`love/game/will_charge.lua` and `love/game/npc_action.lua` from the real ROM records;
`tools/check_npc_status_effect_oracle.py` matches all four spell/item routes exactly across decoded
records, mana/Will changes, four-vulnerable/four-immune writes over eight slots, recast replacement,
five selected-action classes and retained-bit expiry, and rejects an unsuppressed Sleep action.
