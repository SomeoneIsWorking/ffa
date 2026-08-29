---
id: 104
title: Native session had no bounded FFA script effects
status: resolved
symptom: The native session owned progression and inventory but had no ported boundary for the FFA script opcodes that test flags or grant/remove rewards
tags: native-game,progression,inventory,events,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S016
---

Root cause: FFA room scripts mutate persistent flags, money, and inventory through opcode handlers;
those effects were absent even after their destination state owners existed. The opcode handlers
also set flag 5 when a reward cannot fit and flag 6 when a money cost cannot be paid.

Resolution: `godot/game/native_script_events.gd` is the native effect boundary. It preserves the
IfFlags high-bit condition convention, the one-based item/magic/equipment table indexing, indexed
give/remove operations, money saturation/spending, and automatic flags 5/6. The Godot session
composes this owner through `apply_native_script_event`, and focused plus real-ROM session tests
exercise the same production path.

Remaining gaps: this owner deliberately does not emulate script cursors, room triggers, message
windows, fades, room loads, NPC movement, or the meanings of individual story flags. A future
authored event runner must own those concerns rather than expanding this effect object or the
session entry point.
