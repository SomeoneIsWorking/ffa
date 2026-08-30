---
id: 121
title: Native sword hits ignored FFA directional NPC shields
status: resolved
symptom: A native sword hit always advances to damage arithmetic even when the target stat row marks a directional shield facing the attack.
tags: godot,native-game,combat,shield,ffa,s016
created: 2026-08-30
updated: 2026-08-30
---

Root cause: `godot/game/combat_resolver.gd` stops at geometric first-hit selection and the target snapshot omits both the decoded shield property and the live NPC direction required by bank03:`npcTestShield`. The production session therefore cannot execute the source shield branch before elemental and damage arithmetic. Proper fix: expose those semantic inputs, port the exact dominant-axis/diagonal/same-position direction decision, return a shielded first hit, and ensure the session consumes no damage RNG or queued damage on that branch. Natural coverage by an authored shield-bearing NPC remains a separate roster/content concern; do not add an unrelated enemy merely as a test fixture.

### Resolution (2026-08-30)
FfaCombatResolver now ports the source dominant-axis, exact-diagonal, and same-position collision direction plus stat-row bit-$40/live-facing shield predicate. ActiveAttack supplies its FFA direction mask, NativeNpcRoster exposes decoded shield and live direction, and NativeGameSession clears pending damage and returns before RNG on a block. Forty-four focused checks, 95 real-ROM session checks, the full combined gate, and claim C124 cover the result; natural authored shield-enemy/live differential coverage remains explicitly separate.

### Reopened (2026-08-30)
Source re-audit found the misleading bank00:$039a comment was followed instead of the register flow: the routine swaps B/C and returns the original target-to-interactor direction. The native resolver currently computes interactor-to-target, so front/back shield orientation is reversed. Issue reopens until the shared direction seam is corrected and reverified.

### Resolution (2026-08-30)
Corrected the shared collision direction to the source target-to-interactor register flow, updated NPC shield front/back/diagonal/same-position coverage, and proved the forced production shield hit branches before damage RNG. The complete 2026-08-30 gate passed with 48 Godot suites, 98 real-ROM session checks, 49/49 CTest, both live oracles, and all 56 aggregate clang-tidy translation units; C125 supersedes falsified C124.
