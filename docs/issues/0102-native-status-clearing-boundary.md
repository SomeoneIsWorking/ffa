---
id: 102
title: Native status flags had no clear-effect boundary
status: resolved
symptom: The native session could model HP, mana, items, and spells but could not clear FFA poison, dark, stone, or moogle state
tags: native-game,status,item,spell,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S012,S016
---

Root cause: FFA stores the player's persistent statuses in one byte at `wStatusEffect`, while
status-healing items and Heal use decoded masks plus a spell-specific all-clear override. The
native session had no owner for that byte and no way to distinguish persistent flags from the
separate timer, damage, graphics, and music behavior that still needs porting.

Resolution: `godot/game/player_status.gd` now owns the bounded status byte and clear operation.
`godot/game/item_effects.gd` ports the decoded Pure/Eyedrp/Soft/Moogle/Unicorn masks, and
`godot/game/spell_effects.gd` ports Heal `$02`'s clearable mask without consuming Will or RNG.
The production session self-test verifies Pure's poison-only clear, Heal's all-clearable behavior,
Fuji's-ask preservation, mana/Will ownership, and unchanged RNG state. Status infliction, timers,
damage/status interactions, and graphics/music reactions remain explicit gaps.
