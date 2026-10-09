---
id: 181
title: NPC behaviour selection refused any NPC whose HP is over 255
status: resolved
symptom: Topple's villagers never walked; their actor stopped at the behaviour boundary with "NPC and player HP must be unsigned bytes".
tags: love,npc,behaviour,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Reproduction

Walk into Topple 0E(0,1) and tick the App: villager object 7 (HP 1008) stays at its spawn tile and its
actor reports `behavior_boundary`.

## Cause

`love/game/npc_behavior.lua:tick` required player and NPC HP to be bytes. Spawn HP is the stat row's
base HP times four (`love/game/npc_spawn_state.lua`), and call_03_41fc 03:422C compares getHP with the
NPC's runtime +$0C word through sub_HL_DE: both are 16-bit.

## Resolution

Both HP inputs are validated as 16-bit words.

## Tests

`love/game/npc_behavior_selftest.lua`: a 1008 HP villager against a 19 HP player selects its second
selector row; $3F0 HP selects the first; $10000 refuses.
