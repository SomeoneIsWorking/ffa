---
id: 183
title: An NPC push does not reset its behaviour, and talks ignore the hurt player and wNPCDroppingChest
status: resolved
symptom: After a push the LÖVE NPC keeps its current action; a knocked-back player can still talk; a room-story talk script that converts its NPC into a chest has no object to convert.
tags: love,npc,collision,S007
created: 2026-10-09
updated: 2026-12-23
state-items: S007
---

## Gaps

- call_03_4e15 (03:4E15) after a push sets the NPC runtime's behaviour index (+4) and +5 to 0 and its
  move delay (+1) to 1. `love/app/object_touch.lua` resets only the collision flags; the mapping of
  those runtime bytes onto the LÖVE NPC entry and actor is not established.
- The talk gate is mover flags == $C9. The LÖVE player has no hurt collision state ($C1, 01:4F9E), so a
  knocked-back player talks where the guest's would not.
- friendlyCollisionHandling writes wNPCDroppingChest before every talk; only death chests record it
  (`ChestSession.active_object_id`). `scriptOpCodeChangeIntoEmptyChest` 00:2CE8 in a room-story talk
  script has no object.

## Proper fix

Map the NPC runtime record's +1/+4/+5 onto `love/game/npc_actor.lua`'s state and reset them on push;
give the player owner the $C1 hurt flags; pass the talker's object ID into the room-story session.

## Resolution (2026-12-23)

`love/app/object_touch.lua` marks a pushed NPC, and `love/game/npc_actor.lua` drops its action and waits one tick, as call_03_4e15 does. A
player who blinks from a blow neither talks nor pushes. The talker's object ID has been in the story session since `$AF` was ported (plan
0193 row 8). Checked by `love/app/shop_talk_selftest.lua` and `love/game/npc_actor_runtime_selftest.lua`.
