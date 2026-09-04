---
id: 104
title: Native session had no bounded FFA script effects
status: resolved
symptom: The native session owned progression and inventory but had no ported boundary for the FFA script opcodes that test flags or grant/remove rewards
tags: native-game,progression,inventory,events,ffa
created: 2026-08-29
updated: 2026-08-31
state-items: S007,S010,S016
---

Root cause: FFA room scripts mutate persistent flags, money, and inventory through opcode handlers;
those effects were absent even after their destination state owners existed. The opcode handlers
also set flag 5 when a reward cannot fit and flag 6 when a money cost cannot be paid.

Resolution: `godot/game/native_script_events.gd` is the native effect boundary. It preserves the
IfFlags high-bit-clear/low-bit-set condition convention, the one-based item/magic/equipment table indexing, indexed
give/remove operations, money saturation/spending, and automatic flags 5/6. The Godot session
composes this owner through `apply_native_script_event`, and focused plus real-ROM session tests
exercise the same production path.

The follow-on boundary is now split cleanly: `godot/game/native_authored_event_runner.gd` sequences
authored effect/wait steps with a bounded fixed-step cursor, and
`godot/world/authored_event_triggers.gd` resolves authored room/cell positions on the shared
1/16 lattice with one-shot consumption. The session exposes the runner through
`start_native_authored_event` and advances it before gameplay ticks; runner effects still delegate
to this same production effect owner. `set_music` now delegates request 0..30 to the audio owner,
matching the source `sSET_MUSIC` effect and its durable `wMusic` selection.

Remaining gaps: this effect owner and the semantic runner deliberately do not emulate raw script
cursors, message windows, fades, room loads, NPC movement, or the meanings of individual story
flags. Positional trigger data and UI/transition event operations still need authored content and
separate owners rather than expansion of this effect object or the session entry point.
