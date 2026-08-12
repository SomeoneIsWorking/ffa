---
id: C004
kind: claim
status: holds
created: 2026-08-06
tags: state-view,entities
depends: src/game/state.cpp#sample, scripts/check-state.sh
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:22
---

## Claim

The native state view's entity table agrees with the running game: the player is object slot 4, and its position matches the sprite the game's own code emitted.

## Evidence

scripts/check-state.sh: replay of tests/fixtures/ingame.log reaches map $01 room (4,7); OAM cross-check matches 1/1 on-screen entity within 16px (worst 16px); player slot 4 carries collision $c9 as createPlayerObject (bank01:5090) sets it. Gate exits 1 when the ROM is missing and fails when the fixture is truncated.

## What would falsify it

the OAM cross-check reporting 0 on-screen entities (it then compared nothing), or slot 4 losing collision $c9 — both are asserted by the gate

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: ./scripts/check-state.sh green across 2 fixtures, 7 entities total — 'player is slot 4 with collision $c9', 'six entities on screen', 'ALL six match real sprites', and the OAM cross-check pairs 6/6 on-screen entities to visible sprites within 16px.
