---
id: C073
kind: claim
status: falsified
created: 2026-08-22
tags: patterns,terrain,warnings
depends: src/world/room_patterns.cpp#synthesize_room_scene
reconfirmed: 2026-08-22
verified_at: 2026-08-22 13:05:32
falsified_on: 2026-08-27
---

## Claim

Reusable pattern objects recover their floor from the nearest classified walkable-ground cell, preferring the same terrace, rather than assuming metatile `$00` is grass.

## Evidence

The room-pattern regression uses an outdoor `$24` courtyard with no `$00` cell and verifies the synthesized object floor remains `$24`. The 2936-step headless connected-world replay builds 25 chunks with zero missing-floor warnings.

## What would falsify it

a reusable object over a room with walkable ground emits a missing-floor warning or paints a hard-coded different ground metatile

## Re-confirmed 2026-08-22

The courtyard regression proves nearest classified ground is selected without metatile 00; the 2936-step headless connected-world replay emitted zero missing-floor warnings, and the full verifier passed.

## Re-confirmed 2026-08-22

The landed courtyard regression proves nearest real walkable ground is selected without metatile 00, the full headless replay emits no missing-floor warning, and all 20 tests pass.

## FALSIFIED 2026-08-27

The product no longer has inferred terrace levels, so 'preferring the same terrace' is not a valid behavior. Reusable models still select the nearest real walkable-ground metatile on the shared source plane; C099 owns the replacement product contract.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
