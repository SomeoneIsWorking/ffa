---
id: 24
title: Wander cannot escape confined interiors; DX room coverage is 1
status: open
symptom: Six seeded 60k-frame wanders from a DX gameplay save all stayed in map $04 room (4,1); the player moves freely but never finds the exit
tags: harvest,coverage
created: 2026-08-06
updated: 2026-08-06
---

The lawnmower sweep works in open areas (it found 15 rooms across six maps on the base ROM) but not in small interiors, where the exit is a single tile and the sweep never lines up with it.

Consequence: only ONE DX room has been harvested with palette data, so the per-metatile colour table covers one room of one map. The join itself is verified there (15/15 metatiles, 0 conflicts); the COVERAGE is what is missing.

Ideas not yet tried: seed the wander from several different save states rather than one; drive toward the room edge nearest an unexplored neighbour using wRoomX/wRoomY; or read the room script table, which names the exits.
