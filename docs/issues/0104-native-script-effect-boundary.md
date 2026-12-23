---
id: 104
title: Native session had no bounded FFA script effects
status: resolved
symptom: The native session owned progression and inventory but had no ported boundary for the FFA script opcodes that test flags or grant/remove rewards
tags: native-game,progression,inventory,events,ffa
created: 2026-08-29
updated: 2026-12-23
state-items: S007,S010,S016
---

Root cause: FFA room scripts mutate persistent flags, money, and inventory through opcode handlers;
those effects were absent even after their destination state owners existed. The opcode handlers
also set flag 5 when a reward cannot fit and flag 6 when a money cost cannot be paid.

Resolution: `love/game/script_events.lua` is the native effect boundary. It preserves the
IfFlags high-bit-clear/low-bit-set condition convention, the one-based item/magic/equipment table indexing, indexed
give/remove operations, money saturation/spending, and automatic flags 5/6. The LÖVE session
composes this owner through `apply_native_script_event`, and focused plus real-ROM session tests
exercise the same production path.

The follow-on boundary is now split cleanly: `love/game/native_authored_event_runner.gd` sequences
authored effect/wait steps with a bounded fixed-step cursor, and
`love/game/room_story_events.lua` resolves authored room/cell positions on the shared
1/16 lattice with one-shot consumption. The session exposes the runner through
`start_native_authored_event` and advances it before gameplay ticks; runner effects still delegate
to this same production effect owner. `set_music` now delegates request 0..30 to the audio owner,
matching the source `sSET_MUSIC` effect and its durable `wMusic` selection.

Remaining gaps: this effect owner and the semantic runner deliberately do not emulate raw script
cursors, message windows, fades, room loads, NPC movement, or the meanings of individual story
flags. Positional trigger data and UI/transition event operations still need authored content and
separate owners rather than expansion of this effect object or the session entry point.

## LÖVE product status (2026-09-30)

`love/game/script_events.lua` and the room-story owners exist; positional triggers, UI/transition event operations and individual story-flag meanings are still open (see also issue 144).

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-12-23)

The room-story runner performs all of the script operations FFA's rooms use, with the tile triggers, message windows, fades, room loads and NPC
moves this entry left open (plan 0193). `tools/play_room_scripts.lua` plays every script of every built room to its end, and
`love/app/ending_selftest.lua` plays the ending.
