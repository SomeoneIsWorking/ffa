---
id: 262
title: A chain we invented leads a new player to death beside the arena
status: fixed
symptom: Right after the arena a chain hangs on the castle wall; climbing it ends among monsters of the late game, which kill the hero in about three seconds.
tags: love,stage,design,balance
created: 2026-12-25
updated: 2026-12-26
state-items: S005
---

# 0262: A chain we invented leads a new player to death beside the arena

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

Save 02 (level 1, 19 HP) starts right below it, in 01 (3,6). `up:40 up:30 up:30` climbs into 01 (3,5); `wait:200` later the
hero is dead, and the game is back at the title screen (`castle-chain.png`). Climbing with `up:120` in one go died too.

FFA's own room (3,6) has a solid wall there: no chain and no way up. Ours is `climb vine 37 54` and `hung chain 37 54` in
`data/diorama/stages/01-glaive-castle.stage`, made because the story throws the hero down that wall. A chain is a clear invitation, and the
hero wakes right below it.

## Fixed

The chain is gone from `01-glaive-castle.stage`, so the wall is as solid as FFA's; the story still throws the hero over it. With the keys above
he stands at its foot.
