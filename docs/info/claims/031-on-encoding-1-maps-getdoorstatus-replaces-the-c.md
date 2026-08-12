---
id: C031
kind: claim
status: holds
created: 2026-08-12
tags: collision,re
depends: src/world/collision.cpp#tile_collision
---

## Claim

On encoding-1 maps getDoorStatus REPLACES the C register with a door-slot mask (8/4/2/1, wrapping every four slots, bit 7 set when the record's second (x,y) pair matched) — so the same bit tests at $19f1/$19bc read a door slot there and a movement heading on encoding-0 maps.

## Evidence

Transcribed from checkMovingInPossibleDoorLocation (bank00:$2385) and getDoorStatus ($23b9) with Ghidra for control flow and the listing for registers. Verified against the game: the exact oracle's door calls go from 29 answered / 17 declined to 38 answered / 8 declined on tests/fixtures/enemies.log, all 38 agreeing with the Z flag the game branched on, 0 disagreements. It also accounts for the C values a --trace turned up that no direction reading could explain -- $81, $84 and $88 are mask|bit7. Six mutations of the lookup each fail tests/world_tests.cpp, including a transposed (x,y) key.

## What would falsify it

A disagreement on an encoding-1 door call (the gate prints DOOR PATH ... N DISAGREED). Also: the 38 agreements come from ONE fixture on maps $01/$04, and the 8 that still decline are all the $199c branch — if transcribing $199c changes any currently-answered verdict, this transcription shares a fault with it. Note B (the door's own value, from wDoorStates and wRoomTileDataPointer) is deliberately not modelled on the grounds that nothing in the collision branch reads it; if any caller is found that does, that reasoning fails.
