---
id: 206
title: A loaded save fought with the starting gear
status: resolved
symptom: After loading a save the menu showed the right gear in use, but the hero swung the first sword and had the first armour's defence until something was equipped again.
tags: love,save,combat,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player, whose Battle axe no longer felled a tree after a load. Restoring a save put the gear into the pack
(`love/game/inventory.lua`) and then worked out attack and defence again from what the combat state still held, which was the gear of
a new game. `love/game/session_snapshot.lua` now takes it from the pack, as equipping does. `love/app/save_resume_selftest.lua` covers it.

The story player loads a save before each chapter it repeats, so its counts of healing up to here were too high.
