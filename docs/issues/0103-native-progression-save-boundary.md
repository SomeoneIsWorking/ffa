---
id: 103
title: Native session had no progression or save boundary
status: resolved
symptom: The native Godot session started from a fixed combat fixture and had no resumable progression state or save/load API
tags: native-game,progression,save,persistence,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S016
---

Root cause: FFA stores progression across level, capped experience, money, and a 128-bit script
flag bank, while its SRAM load rebuilds derived state and deliberately does not restore transient
timers or Will charge. The native session had no owner for those generic fields and no portable
snapshot boundary.

Resolution: `godot/game/progression_state.gd` owns the bounded progression fields, FFA's
999999 experience saturation, and generic script-flag operations. `godot/game/native_save_store.gd`
provides a versioned, SHA-256-checked native envelope with two `user://` slots; it does not emulate
FFA SRAM or MBC2 writes. `native_game_session.gd` composes snapshots for progression, inventory,
HP/MP, persistent status flags, player stats, defense, and authored location, rejects unsupported
locations, and clears attack/damage state while reconstructing room actors on load. Schema v3
deliberately excludes FFA's transient RNG, Will gauge, main state, NPC records, and projectiles
(claim C116). Focused and real-ROM session tests cover round-trip restoration, room-runtime
reconstruction, and corrupted/out-of-world refusal.

Remaining gaps: level thresholds and story flag meanings are not ported; the native envelope is an
authored-world adaptation rather than an FFA SRAM decoder.
