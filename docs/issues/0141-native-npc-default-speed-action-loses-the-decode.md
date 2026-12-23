---
id: 141
title: Native NPC default-speed action loses the decoded stat speed
status: resolved
symptom: Action $0f leaves the mutable movement speed unchanged after action $0e or another speed override.
tags: love,npc,behavior,S016
created: 2026-09-05
updated: 2026-10-04
---

## Cause

The direct-action dispatcher emitted a speed_source marker for action $0f without a movement_speed result. The actor consumed only movement_speed, and FfaTargetState discarded stat-row byte +0 when decoding. Byte-identical bank03 npcWalkSpeedDefault ($4ffd-$500c) reads the selected stat row through runtime +$10 and writes its first byte to runtime +2.

## Resolution

FfaTargetState now retains immutable default_movement_speed independently of runtime speed in both constructors. The actor supplies it to the direct dispatcher, which returns the concrete speed through the existing mutation path and refuses absent or malformed defaults. Spawn uses the same stat-offset authority. No runtime ROM read is added.

## Evidence

The shipping actor regression first failed eight checks across default speeds 0, 1, 6 and 255. It now passes the $0e->$0f completion sequence and next timer reload. The differential first reported 0f.east.allowed tick 0 after.movement_speed: guest=9 native=246, then matched 496 cases and 37,008 ticks after the fix. The new matrix retains all 480 high-motion cases and adds both speed actions across four directions and two collision verdicts. These are forced action-boundary cases, not organic selector or whole-gameplay coverage.

Affected capability: S016 remains partial.

## LÖVE product status (2026-09-30)

`love/game/target.lua` keeps a default movement speed, but the composed actor's default-speed action is only covered by the oracle issue 0145.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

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
