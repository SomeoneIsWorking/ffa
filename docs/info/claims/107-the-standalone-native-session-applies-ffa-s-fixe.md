---
id: C107
kind: claim
status: holds
created: 2026-08-28
tags: native-game,aom,collision,ffa
depends: src/world/aom_world_geometry.cpp, src/app/native_world_navigation.cpp, src/app/native_game_session.cpp, src/game/native_simulation.cpp, CMakeLists.txt
---

## Claim

The standalone native session applies FFA's fixed one-pixel tick to AoM's stacked-floor and wall collision semantics without either source runtime

## Evidence

AoM source assets.cpp and navigation.cpp establish floor mask 0x7, wall mask 0x1a, highest-floor-below, and a 30-unit step/body height. aom_world_geometry_tests exercises stacked floors, mixed-class steep walls, endpoint contact, and the production NativeGameSession. On the real M0000 cache, 64 right ticks from (77,5,41) stopped at x=78.9375 against the authored x=79 wall. The ffa-native-world link line contains native_session/native_presentation/render/world/core/SDL only and no ffa_game, ffa_gb, or SameBoy.

## What would falsify it

Falsified if a synchronized AoM route trace accepts a transition this adapter rejects (or the reverse) for the same collision triangles and motion interval, or if the native executable acquires a guest-runtime dependency.
