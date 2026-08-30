---
id: 117
title: Port FFA timed stat-buff items
status: resolved
symptom: The native inventory decodes Nectar/Stamina/Wisdom/Will items $34-$37, but item use rejects them instead of applying FFA timed stat boosts and restoring the backed-up stats on expiry or level-up.
tags: godot,item,buff,stats,timer,S010,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

`FfaItemEffects` has no buff-family dispatch and the native simulation has no owner for FFA's
single active stat-backup/timer transaction. The byte-identical source stores all four stats, adds
the two decoded nibble pairs with a `$63` cap, runs for `$258 + 10 * Will charge` ticks, refuses a
second effect while the shared timer is active, and restores the four-byte backup on expiry or
before level-up.

## Evidence target

Ground IDs `$34-$37`, decoded offset-`$b/$c` nibbles, the single-active gate, duration formula,
expiry restore, and level-up clear. Exercise item consumption, combat-total refresh, fixed-tick
expiry, and transient load reconstruction through shipping owners.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Implemented FfaPlayerStatBuff as the one-active four-stat backup/timer owner, added $34-$37 item dispatch and source-ordered consumption, refreshed cached AP/DP through FfaPlayerCombatInputs, separated globally advancing timer state from normal-housekeeping expiry, cleared the transaction before level-up, and reset it only after successful load reconstruction. Claim C120 records the exact item-list, nibble, cap, duration, overlap, expiry, and level-up evidence. The complete repository gate passes with 44 Godot tests, 81 production-session checks, 49 CTest cases, 16 app checks, and 56 clang-tidy translation units.
