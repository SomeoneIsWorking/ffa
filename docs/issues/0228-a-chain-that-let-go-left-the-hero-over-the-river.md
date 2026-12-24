---
id: 228
title: A chain that let go of its post halfway left the hero over the river
status: fixed
symptom: At 00(9,9) a swing from a few pixels behind the brink pulled the hero one tile, over the river, where no direction led out.
tags: love,combat,chain,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

The chain pulls 16 pixels for every record that touches its post. FFA's player swings from the 8 pixel grid; the remake's may stand between its
lines, and from some places only one record touches the post. Issue 0218 is the same thing across the chain's line.

## Fix

`love/app/chain_landing.lua`: once the chain is in, a hero where nobody can stand is drawn on to the next ground, or back to where they swung.

## Test

`love/app/player_attack_selftest.lua` throws the chain over the river of 00(8,10) from 25 pixels in a row. Found by the scripted player (plan 0192).
