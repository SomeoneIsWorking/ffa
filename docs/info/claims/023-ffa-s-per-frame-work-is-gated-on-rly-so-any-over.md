---
id: C023
kind: claim
status: holds
created: 2026-08-11
tags: hooks,timing
depends: src/hooks/overrides.cpp#multiply_hl_by_a, src/gb/machine.cpp#dispatch_read
reconfirmed: 2026-08-22
verified_at: 2026-08-22 16:12:06
---

## Claim

FFA's per-frame work is gated on rLY, so any override that changes a routine's cycle count changes the game

## Evidence

processBackgroundRenderRequests (bank00 $1dda) returns early when rLY >= $8c and its inner copy loop at $1e0e re-tests rLY every iteration, so the number of tile copies a frame completes depends on cycles left. Measured: MultiplyHL_by_A native body agrees with the ROM on 114/114 calls (registers and flags) yet with =on the WRAM diverges 0 bytes at frame 400, 54 at 600, 202 at 1500 of enemies.log, reaching wObjectRuntimeData and wCurrentBossHP. Ruled out: getRandomByte ($2b1e) reads only wRndState0/1 and a ROM table, no timer, no LY.

## What would falsify it

an override whose native body burns the same cycles as the routine it replaces produces byte-identical WRAM over the same replay — that would show the coupling is not cycles

## Re-confirmed 2026-08-22

Re-verified after the address-watch dispatch refactor: hooks tests and all 24 aggregate tests pass; the general override dispatch and rLY timing warning remain unchanged, while the new direct address lists only replace linear observer filtering.
