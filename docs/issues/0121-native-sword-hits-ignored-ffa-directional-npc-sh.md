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
