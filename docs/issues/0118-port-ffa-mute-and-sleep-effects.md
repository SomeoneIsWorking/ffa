---
id: 118
title: Port FFA Mute and Sleep effects
status: resolved
symptom: The native inventory decodes Mute/Sleep spells and Silence/Pillow items, but native effect dispatch rejects them and NPC behavior ignores the already-decoded runtime status bits.
tags: godot,spell,item,npc,status,timer,S010,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

The native player-effect boundary has no enemy-status transaction owner. FFA applies one global Mute timer and one global Sleep timer, sets the corresponding bit only on NPCs whose immunity mask does not intersect the current spell/item element, and gates selected NPC actions while each timer is active.

## Evidence target

Ground unified IDs, decoded duration base, `16 * Will + base`, Will consumption, immunity filtering, recast replacement, timer expiry, and the exact action suppression predicates from the byte-identical disassembly. Exercise the production item/spell controller, authored roster, target state, actor selection, and successful-load transient reset.

## Affected state

- S010
- S016

### Resolution (2026-08-30)
Implemented FfaNpcStatusEffects as the independent global Mute/Sleep timer and immunity-filtered target-bit owner; wired unified spell IDs $03/$04 and item IDs $13/$14 through source-ordered mana/item/Will consumption, exact actor action suppression, menu pause/expiry, and successful-load transient reset. Claim C121 records the byte-identical source contract. The complete repository gate passes with 45 Godot tests, 88 production-session checks, 49 CTest cases, 16 app checks, and 56 clang-tidy translation units.
