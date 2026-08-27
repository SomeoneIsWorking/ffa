---
id: C105
kind: claim
status: holds
created: 2026-08-28
tags: gameplay,native-game,movement
depends: third_party/FFA-Disassembly/src/bank01_player.asm, src/game/native_simulation.cpp
---

## Claim

FFA normal movement advances a speed-1 player by one pixel per logic tick and resolves simultaneous cardinal input in right, left, up, down priority

## Evidence

A 20-frame live dx.state trace under held Right advanced player X 89->108 one pixel on every post-first sample; a held Right+Down trace advanced X only. Byte-identical bank01_player.asm gameStateNormal checks bits 0,1,2,3 in that order at 01:4a38-4a47. native_simulation tests reproduce 20 pixels as 1.25 world units.

## What would falsify it

A settled, unobstructed live FFA trace with speed byte 1 advances by a different per-tick displacement, or a simultaneous direction pair chooses a direction earlier than the recorded branch order permits
