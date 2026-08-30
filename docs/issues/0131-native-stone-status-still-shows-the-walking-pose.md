---
id: 131
title: Native Stone status still shows the walking pose
status: resolved
symptom: The Godot player billboard selects its walking texture whenever native movement succeeds, so an active Stone status still animates the player even though FFA clears the walk-phase bit before sprite selection.
tags: godot,player,status,stone,presentation,S016
created: 2026-08-30
updated: 2026-08-30
---

Root cause: bank01 `getModifiedPlayerState` at `$4979-$4984` reads `wPlayerSpecialFlags`
bit 2 and clears bit 4 of the sprite-selection byte when player-freeze flag bit 3 is not active.
The surrounding normal input path still evaluates and applies d-pad movement. The native billboard
consumes `player.walking` directly and receives only a Moogle boolean, so it cannot apply Stone to
animation selection. Proper fix: pass the live bounded status byte to the presentation owner,
reuse the existing standing/walking pose cache, prove a moving native player selects the
directional standing pose while Stone is active, and correct the registry language that called
this a movement effect.

### Resolution (2026-08-30)
The production session now passes the complete live status byte to `PlayerBillboard`. Its
presentation owner preserves successful movement but masks the walking phase while Stone is
active; the focused real-scene test proves standing-east under Stone and walking-east after clear
from the same cached pose set. Claim C130 records the corrected source behavior.
