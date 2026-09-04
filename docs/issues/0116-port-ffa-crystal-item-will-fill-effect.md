---
id: 116
title: Port FFA Crystal item Will-fill effect
status: resolved
symptom: The native inventory decodes and can equip Crystal item $32, but item use rejects it instead of setting the Will gauge to FFA's $40 maximum.
tags: godot,item,will,inventory,S010,S016
created: 2026-08-30
updated: 2026-09-04
---

## Root cause

`FfaItemEffects` only recognizes the Cure and status-healing lists. Byte-identical bank02 `itemsListCrystal` routes unified item ID `$32` to `setWillBarMax`, while the native Will owner exposes accumulation and consumption but no cohesive fill operation.

## Evidence target

Ground the item ID, exact `$40` write, and unchanged Will subpoint in the disassembly. Exercise item consumption and the shipping input/controller path through the same Will owner.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Implemented the disassembly-backed Crystal path through FfaItemEffects, the ordered native player-effect controller, and FfaWillCharge.fill. Item ID $32 is consumed through the shipping edge-triggered C-key path, charge becomes $40, and setWillBarMax leaves the separate subpoint untouched; the production tick still performs its ordinary subpoint accumulation before dispatch. Focused tests and the complete repository gate pass, including 77 production-session checks. Claim C119 records the exact bank02/bank00 evidence and falsifier.

Instrument I039 now compares the live byte-identical guest effect with the shipping controller 4/4:
three charge/subpoint states retain the subpoint while reaching `$40`, and adjacent item `$33`
proves the instrument's no-effect branch. The bounded comparison does not claim guest inventory or
HUD scheduling parity.
