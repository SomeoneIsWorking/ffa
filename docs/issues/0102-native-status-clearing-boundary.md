---
id: 102
title: Native status flags had no lifecycle boundary
status: resolved
symptom: The native session could model HP, mana, items, and spells but could not clear FFA poison, dark, stone, or moogle state
tags: native-game,status,item,spell,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S012,S016
---

Root cause: FFA stores the player's persistent statuses in one byte at `wStatusEffect`, while
status infliction, periodic effects, expiry, status-healing items, and Heal all enter that state
through separate paths. The native session had no owner for that byte and no way to distinguish
the persistent flags from their timer, damage, graphics, and music behavior.

Resolution: `godot/game/player_status.gd` now owns the bounded status byte, FFA's successful-hit
second-roll mask (`swap(random) & random & mask & $0f`), five 480-tick lifetimes, 60-tick Poison/
Fuji counters, and the bounded periodic HP deltas. `native_game_session.gd` applies this through
the contact/projectile damage boundaries and `player_vitals.gd`, while preserving the separate
clear operation.
`godot/game/item_effects.gd` ports the decoded Pure/Eyedrp/Soft/Moogle/Unicorn masks, and
`godot/game/spell_effects.gd` ports Heal `$02`'s clearable mask without consuming Will or RNG.
The production session self-test verifies Pure's poison-only clear, Heal's all-clearable behavior,
Fuji's-ask preservation, unchanged effect-controller RNG state, the production infliction roll, and
the first Poison tick. Dark palette presentation, Moogle's status music/window timing,
script-driven status calls, and other status sources remain explicit gaps. Stone does not constrain
movement; its source-proven standing-pose projection is implemented separately under claim C130.
