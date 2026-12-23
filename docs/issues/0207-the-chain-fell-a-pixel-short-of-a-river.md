---
id: 207
title: The chain fell a pixel short of a river
status: resolved
symptom: From the west bank of the river at $00 (8,10) the chain never caught the post on the far side, so the airship could not be reached that way.
tags: love,combat,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player. The river is exactly as wide as the chain is long. FFA's player stands with its middle on the very edge
of the water; the remake's ground belongs to the tile it lies in, so walking east or south ends one pixel before the edge.

A swing is now measured from where FFA has the player standing (`love/app/attack_effects.lua`). Where the hero is drawn does not
change. `love/app/player_attack_selftest.lua` throws the chain over that river.
