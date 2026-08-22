---
id: C070
kind: claim
status: holds
created: 2026-08-22
tags: gameplay,enhanced,transitions
depends: src/app/gameplay_runtime.cpp#GameplayRuntime::advance
---

## Claim

Enhanced gameplay never presents the ROM's room-scroll states: it advances through main states `$08`–`$0b` inside one host step and returns only after the destination room is settled.

## Evidence

A 2936-step headless DX replay crossed six room edges; each crossing consumed 38–44 guest frames in one presented step, finished in mainState `$00` with scroll `$00`, emitted no warnings/errors, and produced an exact blocking-readback diorama.

## What would falsify it

a presented enhanced step ends with `wMainGameState` `$08`–`$0b`, or a real crossing becomes visible as intermediate scroll frames
