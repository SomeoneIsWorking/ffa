---
id: C103
kind: claim
status: holds
created: 2026-08-28
tags: terrain,aom,height
depends: src/world/cliff_embedding.cpp#resolve_component_heights, tools/measure_aom_height_reference.py#verify_authored_calibration
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:46:09
---

## Claim

The 14 elevated global FFA plateau components can be calibrated to the exact-room AoM reference at heights 2 through 9 FFA cells without changing any FFA component boundary or upper/lower relation

## Evidence

I029 retained 344528 quarter-cell collision samples inside their named rooms and rejected 406 outside; collision covered 13/15 FFA components and exact visual fallback resolved 15/15. The authored table matches all 14 elevated component medians, and the runtime rejects missing, duplicate, misplaced, or order-reversing anchors.

## What would falsify it

A coordinate-locked rerun changes a component median, any authored height fails its mapped median, or the runtime accepts a calibration that omits or reverses an FFA plateau relation

## Re-confirmed 2026-08-28

Commit 9f0f17c includes the runtime calibration and I029. The real exact-room run retained 344528 owned collision samples, resolved 15/15 components, matched 14/14 elevated authored heights, and the real Vulkan renderer reported heights 0..9.
