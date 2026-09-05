---
id: 142
title: Ordinary attack collision strands player dispatch
status: resolved
symptom: A collision-refused ordinary sword launch leaves player attack state 2, preventing subsequent attack edges; an entered attack state with empty slots is never scheduled.
tags: godot,combat,dispatch,S016
created: 2026-09-05
updated: 2026-09-05
---

## Root cause

The session used object/special presence as its only continuation scheduler and only published
completion after a continuing tick. Ordinary placement can retire the first record, leaving neither
a live slot nor a scheduled completion while the player stays in attack state2. Source launch
`01:4a60–4a68` instead restores state0 immediately when equipped dispatch returns Z. Continuing
`gameStateAttack` calls the real dispatcher even with no slots, then restores state0 at `01:4ede`.

## Resolution

`FfaNativePlayerAttackRuntime.start` reports whether the launch has surviving work. The existing
`FfaNativeAttackStep.publish` handles launch and continuation completion without ticking the launch
twice. `needs_advance` includes entered player attack state independently of object lifetime; an
empty runtime tick reports completion, matching the original dispatcher's zero-survivor return.
The real session regression failed 13/25 checks before the change and passes 25/25 afterward;
the focused publisher fixture passes 104 checks. I045's 20 real-guest lifecycle cases distinguish
accepted/refused launches, entered empty dispatch, timer waiting, and final-record retirement in all
four directions. Its comparator rejects state, slot, timer, record-step and call-count mutations.
