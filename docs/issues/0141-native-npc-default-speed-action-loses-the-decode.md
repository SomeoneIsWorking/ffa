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
