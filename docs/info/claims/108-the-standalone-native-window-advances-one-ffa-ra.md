---
id: C108
kind: claim
status: falsified
created: 2026-08-28
tags: native-game,aom,streaming,input
depends: src/app/native_world_window.cpp, src/app/player_input.cpp, src/app/native_world_probe_main.cpp, src/game/timing.h, tests/aom_world_geometry_tests.cpp, CMakeLists.txt
falsified_on: 2026-08-28
---

## Claim

The standalone native window advances one state owner at the DMG frame cadence and streams bounded AoM neighborhoods when the player crosses a room boundary, without either source runtime

## Evidence

A finite real M0000 --play run started at (19.875,2,8.125) in room (1,1), applied four scripted right ticks at the shared 59.7275 Hz DMG frame cadence, crossed to (20.125,2,8.125) in room (2,1), and logged one 9-room stream of 4,209 exact triangles before the crossing and one 9-room stream of 3,493 exact triangles after it. The real-cache acceptance test independently finds an interior boundary and crosses it through production NativeGameSession. The ffa-native-world link line contains no ffa_game, ffa_gb, or SameBoy. This does not claim to reproduce FFA's evidenced occasional zero/catch-up logic ticks.

## What would falsify it

A real-cache native run changes room without replacing the bounded mesh, advances at a cadence other than the shared DMG frame constant, fails the production boundary-crossing acceptance, or acquires a guest-runtime dependency

## FALSIFIED 2026-08-28

The standalone native target now intentionally streams checked-in authored terrain and no longer uses AoM geometry; the old AoM-cache proposition is retired by the native-world ownership change.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
