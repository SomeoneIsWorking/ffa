---
id: 209
title: The cave the desert's palms open stopped the game
status: resolved
symptom: Walking an eight round the two palms at $00 (2,12) ended in "opens a cell the authored world has no ground for", so Medusa's cave could not be entered.
tags: love,world,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player. A script that opens a tile must find ground for it. A cave's mouth needs none: FFA enters it by touching
its picture, from the ground before it.

A tile that runs a script when touched now opens without ground (`love/game/room_tile_mutation.lua`). The stage file's
`cave 27 96 behind=$51` hides the mouth behind plain rock until FFA draws its cave there (`love/render/stage_cave.lua`).
`love/app/stage_story_selftest.lua` checks both.
