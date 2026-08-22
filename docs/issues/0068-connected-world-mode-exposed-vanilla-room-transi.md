---
id: 68
title: Connected-world mode exposed vanilla room transitions
status: resolved
symptom: Crossing an edge in the interconnected world enters the original Game Boy screen-scroll states and produces broken intermediate scenes.
tags: gameplay,transition,connected-world,scheduler
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

The project had a connected renderer but no connected gameplay cadence: both the reference and enhanced views presented every guest frame, including wMainGameState $08-$0b. That conflated a renderer toggle with a gameplay mode.

## Resolution

`app::GameplayRuntime` makes vanilla/enhanced explicit. Vanilla presents one guest frame per step. Enhanced advances from the first $08-$0b room-scroll state to the first non-scroll state before returning one presented step. A headless replay crossed map $00 (10,9)->(11,9): 44 guest frames compressed into one step, final state $00, scroll $00. Headless diagnostics remain vanilla unless `--gameplay enhanced` is explicit.
