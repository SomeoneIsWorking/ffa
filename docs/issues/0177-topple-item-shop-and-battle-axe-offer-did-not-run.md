---
id: 177
title: The Topple item shop's sOPEN_SHOP and the Battle Axe offer did not run
status: resolved
symptom: Talking to Topple's salesman did nothing, and its script stopped at sOPEN_SHOP $F6, so the Key, the Mattock and the Battle Axe could not be bought.
tags: love,shops,scripts,npc,S005,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S005, S007, S015
---

## Reproduction

Enter 02(0,0) through Topple's house at 0E(1,0) (location 0), or from 00(12,7)'s touch (4,3)
(script_03a1, location 1), and walk north into the salesman below his counter from (112,80). The
guest runs script_0260 with A = $08, C = $81 and opens vendor 0 (01.4 clear) or 1; at location 1 it
first calls script_0549, the `<13>` Battle Axe offer for 150 GP.

## Cause

Four owners were missing, each on the path:

- `love/app/chest_session.lua:try_touch` only started death-chest scripts; talking to a class-$8x NPC
  (friendlyCollisionHandling 03:4574, .scriptOnTouch 01:5010) was not ported (issue 0182).
- `love/assets/room_story_program.lua` had no `$F6`, `$09` or `$0A`.
- `love/game/message_controller.lua` required `<10>` and `<11>` in every message and one `<12>` per page,
  so script_0549's window that stays open across messages and its `<13>` could not run.
- `love/assets/npc_spawn.lua:decode` read the spawn tile bytes as Y, X, so the salesmen stood at the
  wrong tiles (issue 0180).

## Resolution

- `love/game/shop_window.lua` (window flow), `love/game/vendor.lua` (stock, purchase and sale rules) and
  `love/assets/vendor_inventories.lua` (vendorInventories 02:64EA) port the vendor; the runner waits in
  `WAITING_SHOP` while the session drives the window.
- `$09` sIF_EQUIPED and `$0A` sIF_INVENTORY share the `$08` branch and ask `Inventory:has_equipped` and
  `Inventory:owns` with unified inventory IDs.
- The message controller runs the decoder's step stream; `<13>` answers through ScriptEvents'
  `yes_no_answer` (sound $12, flag 127).
- `love/app/object_touch.lua` ports the talk.

## Tests

- `love/game/shop_window_selftest.lua`: vendor 0's stock and prices, the refusals and the sell rules.
- `love/game/message_selftest.lua`: `<12>` where it stands, release-then-press, and `<13>`.
- `love/app/shop_talk_selftest.lua`: through App:update, the Key (15 GP), the Mattock from vendor 1
  (60 GP) and, at location 1, Yes to the offer takes 150 GP for the Battle Axe; an owned axe skips it.
  On the pre-change tree it fails at "the salesman runs script_0260".

The purchase was not compared against the SameBoy oracle; the rules come from the disassembly.
