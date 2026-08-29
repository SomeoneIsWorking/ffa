---
id: 101
title: Native magic selection had no spell effect boundary
status: resolved
symptom: The native menu could select a known spell but casting it did not spend mana, consume Will, or change player state
tags: native-game,inventory,spell,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S012,S016
---

Root cause: native magic selection stopped at an equipped ID. The FFA Cure spell also has a
different effect path from Cure-family items: it spends its decoded mana cost, uses the random
byte with the spell field as divisor, adds the remainder to a Wisdom-scaled quotient, and applies
a Will-derived factor before clearing Will.

Resolution: `godot/game/spell_effects.gd` ports the evidenced Cure spell `$01` calculation and
Heal spell `$02` status-clearing result, while the session's adapted V key owns the conditional
random-state advancement, mana spending, Will consumption, HP application, and status mutation
through the existing native owners. Other spells, status presentation, and damage effects remain
explicit gaps; hit-driven status infliction and periodic timing are tracked by issue 102.
