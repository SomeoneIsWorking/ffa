---
id: 111
title: Native startup substitutes a combat fixture for FFA new-game state
status: open
symptom: The default startup state was a fixture with Cure/spell-only inventory, zero DP, no Wisdom field, and no startup file selection, so it cannot honestly offer New Game.
tags: love,startup,new-game,state,s016
created: 2026-08-30
updated: 2026-09-30
---

Root cause: native_game_session initializes gameplay directly from data/diorama/native-combat.txt. That fixture conflates deterministic test inputs with durable player state and models only one weapon plus three stats. The byte-identical disassembly shows initStartingStatsAndTimers owns four stats, empty inventories, six raw equipped fields, derived AP/DP, level/XP/money/status/Will, while title New Game separately runs script 03c9 to load the opening room and NPCs. The FFA RNG seed is not a fixed new-game constant: titleScreenInit sources it from save-integrity register results and VBlank advances it. Proper fix: add a cohesive canonical new-game state owner, verify its deterministic fields against a live guest invocation, preserve an injectable deterministic RNG seam for tests, initialize every represented native owner from that state, and only then expose startup New Game/load selection. Success: production no longer reads the combat fixture; Wisdom and canonical defensive gear/DP are represented; fixture-only Cure/spell grants disappear; exact deterministic initial fields have a positive-and-mutated oracle; startup UI can distinguish New Game from native save slots without lying.

### Resolution (2026-08-30)
Replaced the fixture with love/game/new_game_state.lua, validated its ROM-decoded loadout, initialized all represented native owners from it, removed fixture-only Cure/spell grants and obsolete fixture files, added Wisdom to the durable native player-stat projection, and added I034's live SameBoy-vs-native oracle. Native save schema v3 now correctly excludes the transient Will gauge (claim C116). The complete scripts/verify.py gate passes, including exact comparison of 84/84 inventory/equipped bytes and all startup scalars plus mutation rejection.

## LÖVE product status (2026-09-30)

No LÖVE canonical new-game owner exists; issue 0148.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.
