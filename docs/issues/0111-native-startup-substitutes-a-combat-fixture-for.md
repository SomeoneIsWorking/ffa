---
id: 111
title: Native startup substitutes a combat fixture for FFA new-game state
status: resolved
symptom: The default startup state was a fixture with Cure/spell-only inventory, zero DP, no Wisdom field, and no startup file selection, so it cannot honestly offer New Game.
tags: love,startup,new-game,state,s016
created: 2026-08-30
updated: 2026-10-04
---

Root cause: native_game_session initializes gameplay directly from data/diorama/native-combat.txt. That fixture conflates deterministic test inputs with durable player state and models only one weapon plus three stats. The byte-identical disassembly shows initStartingStatsAndTimers owns four stats, empty inventories, six raw equipped fields, derived AP/DP, level/XP/money/status/Will, while title New Game separately runs script 03c9 to load the opening room and NPCs. The FFA RNG seed is not a fixed new-game constant: titleScreenInit sources it from save-integrity register results and VBlank advances it. Proper fix: add a cohesive canonical new-game state owner, verify its deterministic fields against a live guest invocation, preserve an injectable deterministic RNG seam for tests, initialize every represented native owner from that state, and only then expose startup New Game/load selection. Success: production no longer reads the combat fixture; Wisdom and canonical defensive gear/DP are represented; fixture-only Cure/spell grants disappear; exact deterministic initial fields have a positive-and-mutated oracle; startup UI can distinguish New Game from native save slots without lying.

### Resolution (2026-08-30)
Replaced the fixture with love/game/new_game_state.lua, validated its ROM-decoded loadout, initialized all represented native owners from it, removed fixture-only Cure/spell grants and obsolete fixture files, added Wisdom to the durable native player-stat projection, and added the differential's live SameBoy-vs-native oracle. Native save schema v3 now correctly excludes the transient Will gauge. The complete scripts/verify.py gate passes, including exact comparison of 84/84 inventory/equipped bytes and all startup scalars plus mutation rejection.

## LÖVE product status (2026-09-30)

No LÖVE canonical new-game owner exists; issue 0148.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04)

Every clause of this issue's success condition now holds in the shipping LÖVE product. Verified, not
asserted:

- **Production no longer reads the combat fixture.** `data/diorama/native-combat.txt` is deleted and
  `grep -rn "native-combat\|native_combat.txt" love/ main.lua` returns nothing outside selftests.
- **Wisdom and canonical defensive gear/DP are represented.** `PlayerStats.NAMES` is
  `{ stamina, power, wisdom, will }`, and the four growth rows and thresholds are owned by
  `love/assets/progression.lua` under claim C117.
- **Fixture-only Cure/spell grants are gone** — `new_game_state.lua` grants nothing the guest does not.
- **An exact deterministic initial state with a positive-and-mutated oracle:**
  `tools/check_new_game_state_oracle.py` reports **84/84 bounded inventory/equipped bytes, 16/16
  script-flag bytes and 16/16 scalars exact**, and its `--selftest` rejects a set script flag, a
  changed AP total and a changed equipped power.
- **Startup can distinguish New Game from save slots without lying.**
  `love/game/title_screen.lua` uses FFA's own dialog `$1f` labels ("New Game" / "Continue"), and
  `Simulation.new` has exactly one construction site behind the title, so no session exists before a
  decision (issue 0112).

The stale LÖVE note above ("No LÖVE canonical new-game owner exists; issue 0148") is superseded:
0148 is resolved and `NewGameState.from_rom` is what `App:start_new_game` adopts.
