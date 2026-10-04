
## Resolution (2026-10-04) — found by both oracle legs hiding it

`NpcAction.WALK_SPEED_DEFAULT` returned `movement_speed = context.default_movement_speed` **without
validating it**. With no decoded default the result carried no `movement_speed`, and `npc_actor.lua`'s
`if result.movement_speed ~= nil` silently kept action `$0e`'s value of 4. The speed was not merely
dropped — a wrong value survived the drop.

Both oracle legs had been **injecting** `case.default_movement_speed`, so neither could see it. Fixes:

1. `love/game/npc_action.lua` — `$0f` now **refuses** when the decoded byte is absent or not a byte,
   naming the family and `$4ffd`, instead of silently reporting a result with no speed.
2. `love/game/npc_spawn_state.lua` — spawn derives the speed from the stat row itself
   (`record_bytes:byte(1)`), the same authority as `base_hp`, and returns `default_movement_speed`
   beside it. One decoder, not two.
3. `love/oracle/npc_action.lua` — no longer injects the guest's byte. It keeps the speed the roster
   decoded from that same stat row and **fails loudly if the two decoders disagree**, so the guest's
   `default_movement_speed` (`rom_byte(0x03, stats, speed)`) is load-bearing rather than assumed.

Evidence: NPC `$14` (cadence) stat speed **9** reaches the motion; the family selftest catches the
`$0f` validation removed and spawn dropping `default_movement_speed`.
`tools/check_npc_action_oracle.py` stays exact at **528/528 cases and 37,760/37,760 ticks** with its
denominator unchanged, and its mutations grew 5 → **11**, one per compared family.
